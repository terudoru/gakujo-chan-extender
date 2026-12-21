#include "../src/webview/webview_navigation_policy.h"

static void main_frame_targets_test() {
  const gchar *names[] = {nullptr, "", "_self", "_top", "_parent"};
  for (const gchar *name : names) {
    g_assert_true(navigation_target_is_main_frame(
        WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION, name));
  }
}

static void other_frame_targets_test() {
  g_assert_false(navigation_target_is_main_frame(
      WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION, "course-frame"));
  const gchar *names[] = {nullptr, "", "_blank", "new-window"};
  for (const gchar *name : names) {
    g_assert_false(navigation_target_is_main_frame(
        WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION, name));
  }
}

static void form_resubmission_test() {
  constexpr auto resubmit = WEBKIT_NAVIGATION_TYPE_FORM_RESUBMITTED;
  constexpr auto reload = WEBKIT_NAVIGATION_TYPE_RELOAD;
  g_assert_true(is_form_resubmission(resubmit, "POST", FALSE));
  g_assert_true(is_form_resubmission(reload, "post", FALSE));
  g_assert_false(is_form_resubmission(WEBKIT_NAVIGATION_TYPE_FORM_SUBMITTED,
                                      "POST", FALSE));
  g_assert_false(is_form_resubmission(resubmit, "POST", TRUE));
  g_assert_false(is_form_resubmission(reload, "GET", FALSE));
  g_assert_false(is_form_resubmission(reload, nullptr, FALSE));
}

static void blob_download_test() {
  const gchar *scope = "https://planner.example/syllabus/";
  const gchar *blob =
      "blob:https://planner.example/381f178c-43f3-405a-870a-777708c1cd27";
  constexpr auto action = WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION;
  const auto policy = [&](const gchar *page, const gchar *target) {
    return blob_download_policy(scope, page, target, action, TRUE);
  };
  g_assert_true(policy(scope, blob) == BlobPolicy::kDownload);
  g_assert_true(policy("https://planner.example:443/syllabus/a?q=1#b", blob) ==
                BlobPolicy::kDownload);
  g_assert_true(blob_download_policy(nullptr, scope, blob, action, TRUE) ==
                BlobPolicy::kUnhandled);
  g_assert_true(policy(scope, scope) == BlobPolicy::kUnhandled);
  g_assert_true(blob_download_policy(scope, scope, blob, action, FALSE) ==
                BlobPolicy::kIgnore);
  g_assert_true(blob_download_policy(scope, scope, blob,
      WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION, TRUE) == BlobPolicy::kIgnore);
  const gchar *other_pages[] = {
      nullptr, "about:blank", "http://planner.example/syllabus/",
      "https://x@planner.example/syllabus/", "https://planner.example:444/syllabus/",
      "https://other.example/syllabus/", "https://planner.example.org/syllabus/",
      "https://planner.example/syllabus-archive/",
      "https://planner.example/syllabus%2Fother", "https://planner.example/syllabus/../"};
  for (const auto page : other_pages)
    g_assert_true(policy(page, blob) == BlobPolicy::kIgnore);
  const gchar *suffixes[] = {"?x", "#x", "/child", "9"};
  for (const auto suffix : suffixes) {
    g_autofree gchar *bad = g_strconcat(blob, suffix, nullptr);
    g_assert_true(policy(scope, bad) == BlobPolicy::kIgnore);
  }
  const gchar *invalid[] = {
      "blob:null/381f178c-43f3-405a-870a-777708c1cd27",
      "blob:https://other.example/381f178c-43f3-405a-870a-777708c1cd27",
      "blob:https://planner.example.org/381f178c-43f3-405a-870a-777708c1cd27",
      "blob:https://planner.example/bad", "BLOB:https://planner.example/bad"};
  for (const auto target : invalid)
    g_assert_true(policy(scope, target) == BlobPolicy::kIgnore);
}

int main(int argc, char **argv) {
  g_test_init(&argc, &argv, nullptr);
  g_test_add_func("/navigation-policy/form-resubmission", form_resubmission_test);
  g_test_add_func("/navigation-policy/main-targets", main_frame_targets_test);
  g_test_add_func("/navigation-policy/other-targets", other_frame_targets_test);
  g_test_add_func("/navigation-policy/blob-download", blob_download_test);
  return g_test_run();
}
