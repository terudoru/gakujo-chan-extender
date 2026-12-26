import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const directory = 'android/app/src/main';
  final source = File(
    '$directory/kotlin/net/yoshida/morebettergakujo/DeadlineReminders.kt',
  ).readAsStringSync();

  test('exact-alarm grants reach the non-exported restore receiver on API 31+',
      () {
    final manifest = File('$directory/AndroidManifest.xml').readAsStringSync();
    final receiver = RegExp(
      r'<receiver\s+android:name="\.DeadlineReminderRestoreReceiver"[\s\S]*?</receiver>',
    ).firstMatch(manifest)!.group(0)!;
    expect(receiver, contains('android:exported="false"'));
    expect(
        receiver,
        contains(
          'android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED',
        ));
    final handler = source.substring(
      source.indexOf('class DeadlineReminderRestoreReceiver'),
    );
    expect(handler, contains('Intent.ACTION_BOOT_COMPLETED'));
    expect(handler, contains('Intent.ACTION_MY_PACKAGE_REPLACED'));
    expect(
        handler,
        matches(RegExp(
          r'AlarmManager\.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> \{\s*'
          r'if \(Build\.VERSION\.SDK_INT >= Build\.VERSION_CODES\.S\) \{\s*'
          r'DeadlineReminders\.restore\(context\)',
        )));
    expect(handler, contains('DeadlineReminderDelivery.attempt('));
  });

  test('replacement and restore cancel old ids before booking the new list',
      () {
    final replace = source.substring(
      source.indexOf('fun replace('),
      source.indexOf('fun restore('),
    );
    final cancel = replace.indexOf('cancel(context, old)');
    final save = replace.indexOf('save(context, reminders)');
    final book = replace.indexOf('book(context, reminders)');
    expect(cancel, greaterThanOrEqualTo(0));
    expect(save, greaterThan(cancel));
    expect(book, greaterThan(save));
    expect(replace, isNot(contains('DeadlineReminderDelivery.missed(')));
    final restore = source.substring(
      source.indexOf('fun restore('),
      source.indexOf('fun parse('),
    );
    expect(restore, contains('val reminders = load(context)'));
    expect(restore, contains('replace(context, reminders)'));
    expect(restore, contains('DeadlineReminderDelivery.missed('));
    expect(restore, contains('delivered = postReminder(context, reminder, delivered)'));
  });

  test('delivery records stable keys and trigger times before refilling', () {
    final show = source.substring(
      source.indexOf('fun show(context: Context, intent: Intent)'),
      source.indexOf('fun post('),
    );
    expect(show, contains('intent.getLongExtra(EXTRA_AT_MILLIS, 0L)'));
    expect(source, contains('putExtra(EXTRA_AT_MILLIS, reminder.atMillis)'));
    expect(show, contains('intent.hasExtra(EXTRA_DUE_AT_MILLIS)'));
    expect(source, contains('reminder.dueAtMillis?.let { putExtra(EXTRA_DUE_AT_MILLIS, it) }'));
    expect(source, contains('.put("dueAtMillis", reminder.dueAtMillis)'));
    expect(source, contains('item.opt("dueAtMillis")'));
    expect(show, contains('intent.getStringExtra(EXTRA_STABLE_KEY)'));
    expect(source, contains('putExtra(EXTRA_STABLE_KEY, reminder.stableKey)'));
    expect(
        source,
        contains(
            'putExtra(EXTRA_LEGACY_IDS, reminder.legacyIds.toIntArray())'));
    expect(source, contains('.put("stableKey", reminder.stableKey)'));
    expect(source, contains('item.optString("stableKey")'));
    expect(show, contains('DeadlineReminderDelivery.wasDelivered('));
    expect(show, contains('reminder.stableKey, reminder.legacyIds'));
    expect(show, contains('stableKey = reminder.stableKey'));
    final deliver = show.indexOf('postReminder(context, reminder, delivered)');
    final refill = show.lastIndexOf('book(context, current)');
    expect(deliver, greaterThan(show.indexOf('DeadlineReminderDelivery.wasDelivered(')));
    expect(refill, greaterThan(deliver));
    expect(show.indexOf('reminder !in current'), lessThan(show.indexOf('cancel(context, reminder)')));
    final helper = show.substring(show.indexOf('private fun postReminder('));
    final post = helper.indexOf('post(context, reminder.id');
    final record = helper.indexOf('DeadlineReminderDelivery.record(');
    expect(post, greaterThan(0));
    expect(record, greaterThan(post));
    expect(helper.indexOf('.putString(KEY_DELIVERED,'), greaterThan(record));
  });

  test('delivered history loads legacy numeric ids through the bounded parser',
      () {
    final loader =
        source.substring(source.indexOf('private fun loadDelivered('));
    expect(loader, contains('DeadlineReminderDelivery.readHistory('));
    expect(loader, contains('array.opt(it)'));
  });

  test('an early alarm rebooks the current list only for a valid reservation', () {
    final receiver = source.substring(
      source.indexOf('fun show(context: Context, intent: Intent)'),
      source.indexOf('fun post('),
    );
    expect(receiver, matches(RegExp(
      r'if \(reminder !in current\) return\s+'
      r'if \(reminder\.atMillis - System\.currentTimeMillis\(\) > EARLY_WINDOW_MILLIS\) \{'
      r'\s*//[^\r\n]*\s+book\(context, current\)\s+return\s+\}',
    )));
  });

  test('successful per-file downloads retain offered document permissions', () {
    final activity = File(
      '$directory/kotlin/net/yoshida/morebettergakujo/MainActivity.kt',
    ).readAsStringSync();
    final handler = activity.substring(
      activity.indexOf('private fun handleCreateDownloadFileResult('),
      activity.indexOf('private fun handleDownloadRequest('),
    );
    final run = handler.indexOf('runDownload(result)');
    final save = handler.indexOf('performDownloadToUri(args, uri)');
    final persist =
        handler.indexOf('GakujoDocumentPermissions.persistIfOffered(');
    expect(run, greaterThanOrEqualTo(0));
    expect(save, greaterThan(run));
    expect(persist, greaterThan(save));
    expect(handler,
        contains('contentResolver.takePersistableUriPermission(uri, it)'));
    expect(handler.substring(persist),
        matches(RegExp(r'\)\s*saved\s*\}\s*\}\s*$')));
    final worker = activity.substring(
      activity.indexOf('private fun runDownload('),
      activity.indexOf('private fun downloadToPickedFile('),
    );
    expect(
      worker,
      matches(RegExp(
        r'val saved = download\(\)\s*runOnUiThread \{'
        r'[\s\S]*?result.success\(payload\)\s*\}',
      )),
    );
  });
}
