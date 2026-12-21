#ifndef WEBVIEW_ALL_LINUX_WEBVIEW_NAVIGATION_POLICY_H_
#define WEBVIEW_ALL_LINUX_WEBVIEW_NAVIGATION_POLICY_H_

#include <webkit2/webkit2.h>

#include <cstring>

// Never prompt for the initial POST, a redirect within that submission,
// or a GET reload after a POST/Redirect/GET.
inline bool is_form_resubmission(WebKitNavigationType type, const char *method,
                                 gboolean redirect) {
  return !redirect &&
         (type == WEBKIT_NAVIGATION_TYPE_FORM_RESUBMITTED ||
          type == WEBKIT_NAVIGATION_TYPE_RELOAD) &&
         method && g_ascii_strcasecmp(method, "POST") == 0;
}

// More Better Gakujo patch: a download is never permission to display a blob.
enum class BlobPolicy { kUnhandled, kIgnore, kDownload };

inline BlobPolicy blob_download_policy(const gchar *scope, const gchar *document,
                                       const gchar *target,
                                       WebKitPolicyDecisionType type,
                                       gboolean user_gesture) {
  if (!scope || !target || g_ascii_strncasecmp(target, "blob:", 5) != 0)
    return BlobPolicy::kUnhandled;
  if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION || !user_gesture ||
      !document)
    return BlobPolicy::kIgnore;

  g_autoptr(GUri) base = g_uri_parse(scope, G_URI_FLAGS_ENCODED_PATH, nullptr);
  g_autoptr(GUri) page = g_uri_parse(document, G_URI_FLAGS_ENCODED_PATH, nullptr);
  const auto valid_https = [](GUri *uri) {
    return uri && g_strcmp0(g_uri_get_scheme(uri), "https") == 0 &&
           g_uri_get_host(uri) && *g_uri_get_host(uri) &&
           !g_uri_get_userinfo(uri) &&
           (g_uri_get_port(uri) == -1 || g_uri_get_port(uri) == 443);
  };
  if (!valid_https(base) || !valid_https(page) ||
      g_strcmp0(g_uri_get_host(page), g_uri_get_host(base)) != 0 ||
      !g_str_has_suffix(g_uri_get_path(base), "/") ||
      !g_str_has_prefix(g_uri_get_path(page), g_uri_get_path(base)))
    return BlobPolicy::kIgnore;

  g_autofree gchar *prefix =
      g_strconcat("blob:https://", g_uri_get_host(base), "/", nullptr);
  return g_str_has_prefix(target, prefix) &&
                 g_uuid_string_is_valid(target + strlen(prefix))
             ? BlobPolicy::kDownload
             : BlobPolicy::kIgnore;
}

inline gboolean navigation_target_is_main_frame(WebKitPolicyDecisionType type,
                                                const gchar *frame_name) {
  if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
    return FALSE;
  }
  return frame_name == nullptr || *frame_name == '\0' ||
         strcmp(frame_name, "_self") == 0 || strcmp(frame_name, "_top") == 0 ||
         strcmp(frame_name, "_parent") == 0;
}

inline gboolean navigation_is_main_frame(
    WebKitNavigationPolicyDecision *decision, WebKitPolicyDecisionType type) {
  if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
    return FALSE;
  }
#if WEBKIT_CHECK_VERSION(2, 40, 0)
  WebKitNavigationAction *action =
      webkit_navigation_policy_decision_get_navigation_action(decision);
#endif
#if WEBKIT_CHECK_VERSION(2, 56, 0)
  WebKitFrameInfo *frame = webkit_navigation_action_get_target_frame_info(action);
  if (frame != nullptr) {
    return webkit_frame_info_is_main_frame(frame);
  }
#endif
  // Before 2.56 the target name does not identify the destination frame.
  // WebKit 2.54 retargets named and unnamed iframe loads (even target="frame")
  // to _self, so this fallback cannot identify real subframe navigations.
  // Only new-window actions reliably report false; the app's exact PDF viewer
  // URL exception permits its preview iframe on these older versions.
#if WEBKIT_CHECK_VERSION(2, 40, 0)
  const gchar *frame_name = webkit_navigation_action_get_frame_name(action);
#else
  const gchar *frame_name =
      webkit_navigation_policy_decision_get_frame_name(decision);
#endif
  return navigation_target_is_main_frame(type, frame_name);
}

#endif // WEBVIEW_ALL_LINUX_WEBVIEW_NAVIGATION_POLICY_H_
