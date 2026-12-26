package net.yoshida.morebettergakujo

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import android.util.Base64
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import org.json.JSONArray
import org.json.JSONObject

/**
 * Reminders booked ahead of assignment deadlines. They are kept so they can
 * be booked again after a reboot, which clears every alarm.
 * Only the 150 soonest eligible reminders are booked (up to 300 inexact
 * alarms); the full list stays saved for subsequent syncs and restores.
 */
object DeadlineReminders {
    private const val TAG = "DeadlineReminders"
    const val CHANNEL_ID = "gakujo_deadlines"
    const val EXTRA_NOTIFICATION_URL = "net.yoshida.morebettergakujo.NOTIFICATION_URL"
    const val EXTRA_NOTIFICATION_PROOF = "net.yoshida.morebettergakujo.NOTIFICATION_PROOF"
    private const val PREFS = "deadline_reminders"
    private const val KEY_REMINDERS = "reminders"
    private const val KEY_DELIVERED = "delivered"
    private const val KEY_HISTORY = "notification_history"
    private const val KEY_NOTIFICATION_SECRET = "notification_authentication_key"
    private const val EXTRA_ID = "reminder_id"
    private const val EXTRA_STABLE_KEY = "reminder_stable_key"
    private const val EXTRA_LEGACY_IDS = "reminder_legacy_ids"
    private const val EXTRA_AT_MILLIS = "reminder_at_millis"
    private const val EXTRA_DUE_AT_MILLIS = "reminder_due_at_millis"
    private const val EXTRA_TITLE = "reminder_title"
    private const val EXTRA_BODY = "reminder_body"
    private const val EXTRA_URL = "reminder_url"
    private const val EXTRA_HISTORY_ACCOUNT = "history_account"
    private const val EXTRA_HISTORY_URL = "history_url"
    private const val EARLY_WINDOW_MILLIS = 15 * 60 * 1000L
    private const val GROUP_KEY = "net.yoshida.morebettergakujo.DEADLINES"
    private const val SUMMARY_ID = 1

    @Synchronized
    private fun notificationSecret(context: Context, create: Boolean): ByteArray? {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val existing = preferences.getString(KEY_NOTIFICATION_SECRET, null)
        if (existing != null) return try { Base64.decode(existing, Base64.NO_WRAP) } catch (_: IllegalArgumentException) { null }
        if (!create) return null
        val secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
        check(preferences.edit().putString(KEY_NOTIFICATION_SECRET, Base64.encodeToString(secret, Base64.NO_WRAP)).commit())
        return secret
    }

    internal fun notificationProof(secret: ByteArray, url: String): ByteArray =
        Mac.getInstance("HmacSHA256").run {
            init(SecretKeySpec(secret, "HmacSHA256"))
            doFinal(url.toByteArray(Charsets.UTF_8))
        }

    fun isAuthenticNotification(context: Context, url: String, encodedProof: String?): Boolean {
        if (encodedProof == null) return false
        val secret = notificationSecret(context, false) ?: return false
        val provided = try { Base64.decode(encodedProof, Base64.NO_WRAP) } catch (_: IllegalArgumentException) { return false }
        return MessageDigest.isEqual(notificationProof(secret, url), provided)
    }

    data class Reminder(
        val id: Int,
        val title: String,
        val body: String,
        val url: String,
        val atMillis: Long,
        val stableKey: String = id.toString(),
        val legacyIds: List<Int> = emptyList(),
        val historyAccount: String? = null,
        val historyUrl: String? = null,
        val dueAtMillis: Long? = null
    )

    /** Replaces every booked reminder with [reminders]. */
    fun replace(context: Context, reminders: List<Reminder>) {
        for (old in load(context)) {
            cancel(context, old)
        }
        save(context, reminders)
        book(context, reminders)
    }

    fun cancelOtherAccounts(context: Context, account: String) {
        val (kept, removed) = load(context).partition {
            it.historyAccount == null || it.historyAccount == account
        }
        if (removed.isEmpty()) return
        save(context, kept)
        for (reminder in removed) cancel(context, reminder)
    }

    /** Rebooks future alarms and catches up on reminders missed during a reboot. */
    fun restore(context: Context) {
        val reminders = load(context)
        replace(context, reminders)
        var delivered = loadDelivered(context)
        val missed = DeadlineReminderDelivery.missed(
            reminders, System.currentTimeMillis(), delivered.toSet(),
            { it.id }, { it.atMillis }, { it.dueAtMillis }, { it.stableKey }, { it.legacyIds }
        )
        for (reminder in missed) {
            delivered = postReminder(context, reminder, delivered)
        }
    }

    fun parse(raw: List<*>?): List<Reminder> {
        return raw.orEmpty().mapNotNull { item ->
            val map = item as? Map<*, *> ?: return@mapNotNull null
            val id = (map["id"] as? Number)?.toInt() ?: return@mapNotNull null
            val at = (map["atMillis"] as? Number)?.toLong() ?: return@mapNotNull null
            Reminder(
                id = id,
                title = map["title"] as? String ?: "",
                body = map["body"] as? String ?: "",
                url = map["url"] as? String ?: "",
                atMillis = at,
                dueAtMillis = (map["dueAtMillis"] as? Number)?.toLong(),
                stableKey = (map["stableKey"] as? String)?.takeIf { it.isNotBlank() } ?: id.toString(),
                legacyIds = (map["legacyIds"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }.orEmpty(),
                historyAccount = map["historyAccount"] as? String,
                historyUrl = map["historyUrl"] as? String
            )
        }
    }

    fun show(context: Context, intent: Intent) {
        val reminder = Reminder(
            id = intent.getIntExtra(EXTRA_ID, 0),
            title = intent.getStringExtra(EXTRA_TITLE).orEmpty(),
            body = intent.getStringExtra(EXTRA_BODY).orEmpty(),
            url = intent.getStringExtra(EXTRA_URL).orEmpty(),
            atMillis = intent.getLongExtra(EXTRA_AT_MILLIS, 0L),
            dueAtMillis = if (intent.hasExtra(EXTRA_DUE_AT_MILLIS)) {
                intent.getLongExtra(EXTRA_DUE_AT_MILLIS, 0L)
            } else null,
            stableKey = intent.getStringExtra(EXTRA_STABLE_KEY)
                ?: intent.getIntExtra(EXTRA_ID, 0).toString(),
            legacyIds = intent.getIntArrayExtra(EXTRA_LEGACY_IDS)?.toList().orEmpty(),
            historyAccount = intent.getStringExtra(EXTRA_HISTORY_ACCOUNT),
            historyUrl = intent.getStringExtra(EXTRA_HISTORY_URL)
        )
        val current = load(context)
        // An alarm already queued for delivery can outlive cancellation or
        // replacement. Match the current booking before posting or canceling.
        if (reminder !in current) return
        if (reminder.atMillis - System.currentTimeMillis() > EARLY_WINDOW_MILLIS) {
            // The clock may have moved back after the one-shot alarm fired.
            book(context, current)
            return
        }
        // The other alarm booked for this reminder must not show it again.
        cancel(context, reminder)
        val delivered = loadDelivered(context)
        if (!DeadlineReminderDelivery.wasDelivered(
                reminder.id, reminder.atMillis, System.currentTimeMillis(), delivered.toSet(),
                reminder.stableKey, reminder.legacyIds
            )
        ) {
            postReminder(context, reminder, delivered)
        }
        // Advance the booking window even while the app is closed.
        book(context, current)
    }

    private fun postReminder(context: Context, reminder: Reminder, delivered: List<String>): List<String> {
        val now = System.currentTimeMillis()
        if (reminder.dueAtMillis != null && now >= reminder.dueAtMillis) return delivered
        val title = DeadlineReminderDelivery.lateReminderTitle(
            reminder.title, reminder.atMillis, reminder.dueAtMillis, now
        )
        if (!post(context, reminder.id, title.ifBlank { "課題の締切" },
                reminder.body, reminder.url, reminder.historyAccount, reminder.historyUrl)
        ) return delivered
        val history = DeadlineReminderDelivery.record(
            delivered, reminder.id, reminder.atMillis, stableKey = reminder.stableKey
        )
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_DELIVERED, JSONArray(history).toString())
            .apply()
        return history
    }

    fun notificationsAllowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return true
        val manager = context.getSystemService(NotificationManager::class.java)
        return manager.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                manager.getNotificationChannel(CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE)
    }

    /**
     * Posts a deadline notification that opens [url] when tapped. With two or
     * more, Android would otherwise group them under a summary of its own,
     * which opens the app wherever it was and clears them all; this one opens
     * the newest one's page.
     */
    fun post(
        context: Context, id: Int, title: String, body: String, url: String,
        historyAccount: String?, historyUrl: String?
    ): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        try {
            ensureChannel(context)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) return false
            if (!notificationsAllowed(context)) return false
            manager.notify(id, builder(context, id, title, body, url).build())
        } catch (error: RuntimeException) {
            Log.e(TAG, "Failed to post notification", error)
            return false
        }
        if (historyAccount != null) {
            recordHistory(context, historyAccount, title, body, historyUrl)
        }
        DeadlineReminderDelivery.attempt(
            onError = { Log.e(TAG, "Failed to post notification summary", it) }
        ) {
            manager.notify(
                SUMMARY_ID,
                builder(context, SUMMARY_ID, title, body, url)
                    .setGroupSummary(true)
                    .build()
            )
        }
        return true
    }

    private fun historyRows(context: Context): JSONArray {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_HISTORY, null) ?: return JSONArray()
        return try { JSONArray(raw) } catch (_: org.json.JSONException) { JSONArray() }
    }

    private fun recordHistory(context: Context, account: String, title: String, body: String, url: String?) {
        val old = historyRows(context)
        val rows = JSONArray().put(JSONObject()
            .put("account", account)
            .put("title", title)
            .put("body", body)
            .put("url", url)
            .put("postedAtMillis", System.currentTimeMillis()))
        for (index in 0 until minOf(old.length(), 199)) rows.put(old.get(index))
        if (!context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(KEY_HISTORY, rows.toString()).commit()
        ) Log.e(TAG, "Failed to save notification history")
    }

    fun history(context: Context, account: String?): List<Map<String, Any?>> =
        if (account == null) emptyList() else historyRows(context).let { rows ->
            (0 until rows.length()).mapNotNull { index ->
                val row = rows.optJSONObject(index) ?: return@mapNotNull null
                if (row.optString("account") != account) return@mapNotNull null
                mapOf(
                    "title" to row.optString("title"),
                    "body" to row.optString("body"),
                    "url" to row.optString("url").takeIf { it.isNotEmpty() },
                    "postedAtMillis" to row.optLong("postedAtMillis")
                )
            }
        }

    fun clearHistory(context: Context): Boolean {
        replace(context, emptyList())
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().remove(KEY_HISTORY).commit()
    }

    private fun builder(
        context: Context,
        id: Int,
        title: String,
        body: String,
        url: String
    ): Notification.Builder {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        launch.putExtra(EXTRA_NOTIFICATION_URL, url)
        val secret = checkNotNull(notificationSecret(context, true))
        launch.putExtra(EXTRA_NOTIFICATION_PROOF, Base64.encodeToString(notificationProof(secret, url), Base64.NO_WRAP))
        val contentIntent = PendingIntent.getActivity(
            context,
            id,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
                .setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_deadline)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setGroup(GROUP_KEY)
            // Both alarms of a reminder can go off together; sound once.
            .setOnlyAlertOnce(true)
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "課題期限", NotificationManager.IMPORTANCE_DEFAULT)
        )
    }

    private fun book(context: Context, reminders: List<Reminder>) {
        val now = System.currentTimeMillis()
        val alarms = alarmManager(context)
        val delivered = loadDelivered(context).toSet()
        val upcoming = DeadlineReminderDelivery.upcoming(
            reminders, now, delivered, { it.id }, { it.atMillis }, { it.stableKey }, { it.legacyIds }
        )
        for (reminder in upcoming) {
            DeadlineReminderDelivery.attempt(
                onError = { Log.e(TAG, "Failed to book reminder ${reminder.id}", it) }
            ) {
                val pending = pendingIntent(context, reminder, whileIdle = false)
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()) {
                    alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.atMillis, pending)
                } else {
                    // Without exact alarms the system may deliver up to an hour
                    // late, after the deadline. Let it fire early instead.
                    val start = maxOf(now, reminder.atMillis - EARLY_WINDOW_MILLIS)
                    alarms.setWindow(
                        AlarmManager.RTC_WAKEUP,
                        start,
                        reminder.atMillis - start,
                        pending
                    )
                    // A window alarm waits while the phone dozes; this one does
                    // not. Whichever goes off first cancels the other.
                    alarms.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        start,
                        pendingIntent(context, reminder, whileIdle = true)
                    )
                }
            }
        }
    }

    private fun cancel(context: Context, reminder: Reminder) {
        val alarms = alarmManager(context)
        for (whileIdle in listOf(false, true)) {
            DeadlineReminderDelivery.attempt(
                onError = { Log.e(TAG, "Failed to cancel reminder ${reminder.id}", it) }
            ) {
                alarms.cancel(pendingIntent(context, reminder, whileIdle))
            }
        }
    }

    private fun pendingIntent(
        context: Context,
        reminder: Reminder,
        whileIdle: Boolean
    ): PendingIntent {
        val suffix = if (whileIdle) ".IDLE" else ""
        val intent = Intent(context, DeadlineReminderReceiver::class.java).apply {
            action = "net.yoshida.morebettergakujo.REMINDER.${reminder.id}$suffix"
            putExtra(EXTRA_ID, reminder.id)
            putExtra(EXTRA_STABLE_KEY, reminder.stableKey)
            putExtra(EXTRA_LEGACY_IDS, reminder.legacyIds.toIntArray())
            putExtra(EXTRA_AT_MILLIS, reminder.atMillis)
            reminder.dueAtMillis?.let { putExtra(EXTRA_DUE_AT_MILLIS, it) }
            putExtra(EXTRA_TITLE, reminder.title)
            putExtra(EXTRA_BODY, reminder.body)
            putExtra(EXTRA_URL, reminder.url)
            putExtra(EXTRA_HISTORY_ACCOUNT, reminder.historyAccount)
            putExtra(EXTRA_HISTORY_URL, reminder.historyUrl)
        }
        return PendingIntent.getBroadcast(
            context,
            reminder.id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun alarmManager(context: Context): AlarmManager =
        context.getSystemService(AlarmManager::class.java)

    private fun save(context: Context, reminders: List<Reminder>) {
        val array = JSONArray()
        for (reminder in reminders) {
            array.put(
                JSONObject()
                    .put("id", reminder.id)
                    .put("stableKey", reminder.stableKey)
                    .put("legacyIds", JSONArray(reminder.legacyIds))
                    .put("title", reminder.title)
                    .put("body", reminder.body)
                    .put("url", reminder.url)
                    .put("atMillis", reminder.atMillis)
                    .put("dueAtMillis", reminder.dueAtMillis)
                    .put("historyAccount", reminder.historyAccount)
                    .put("historyUrl", reminder.historyUrl)
            )
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_REMINDERS, array.toString())
            .apply()
    }

    private fun load(context: Context): List<Reminder> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_REMINDERS, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { index ->
                val item = array.getJSONObject(index)
                Reminder(
                    id = item.getInt("id"),
                    title = item.optString("title"),
                    body = item.optString("body"),
                    url = item.optString("url"),
                    atMillis = item.getLong("atMillis"),
                    dueAtMillis = (item.opt("dueAtMillis") as? Number)?.toLong(),
                    stableKey = item.optString("stableKey").ifBlank { item.getInt("id").toString() },
                    legacyIds = item.optJSONArray("legacyIds")?.let { ids ->
                        (0 until ids.length()).map { ids.getInt(it) }
                    }.orEmpty(),
                    historyAccount = item.optString("historyAccount").takeIf { it.isNotEmpty() },
                    historyUrl = item.optString("historyUrl").takeIf { it.isNotEmpty() }
                )
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun loadDelivered(context: Context): List<String> {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val raw = preferences.getString(KEY_DELIVERED, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            val values = (0 until array.length()).map { array.opt(it) }
            val history = DeadlineReminderDelivery.readHistory(values)
            if (history != values) {
                // Persist the first migration time so rescans/reboots cannot renew it.
                preferences.edit().putString(KEY_DELIVERED, JSONArray(history).toString()).apply()
            }
            history
        } catch (_: Exception) {
            emptyList()
        }
    }
}

/** Shows a reminder when its alarm goes off. */
class DeadlineReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DeadlineReminderDelivery.attempt(
            onError = { Log.e("DeadlineReminders", "Failed to deliver reminder", it) }
        ) {
            DeadlineReminders.show(context, intent)
        }
    }
}

/** Books reminders again after a reboot, app update or exact-alarm grant. */
class DeadlineReminderRestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DeadlineReminderDelivery.attempt(
            onError = { Log.e("DeadlineReminders", "Failed to restore reminders", it) }
        ) {
            when (intent.action) {
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED -> DeadlineReminders.restore(context)
                AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        DeadlineReminders.restore(context)
                    }
                }
            }
        }
    }
}
