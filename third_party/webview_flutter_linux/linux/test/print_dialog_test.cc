#include "../src/webview/webview_print.h"

#include <gtk/gtkunixprint.h>

namespace {
int failures = 0;
int responses = 0;

void Failed(WebKitPrintOperation *, GError *, WebKitWebView *) {
  ++failures;
}

void Cancelled(GtkDialog *, int response, gpointer order) {
  g_assert_cmpint(response, ==, GTK_RESPONSE_CANCEL);
  ++responses;
  g_assert_cmpint(responses, ==, GPOINTER_TO_INT(order));
}
}  // namespace

int main(int argc, char **argv) {
  if (!gtk_init_check(&argc, &argv)) return 77;
  auto *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  auto *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_container_add(GTK_CONTAINER(window), box);
  auto *view = webkit_web_view_new();
  auto *other = gtk_label_new(nullptr);
  gtk_container_add(GTK_CONTAINER(box), view);
  gtk_container_add(GTK_CONTAINER(box), other);
  auto *web = WEBKIT_WEB_VIEW(view);
  g_autoptr(WebKitPrintOperation) op = webkit_print_operation_new(web);
  g_assert_true(webview_print::Prepare(web, op, Failed) == GTK_WINDOW(window));

  auto *dialog = gtk_print_unix_dialog_new(nullptr, GTK_WINDOW(window));
  auto *child = gtk_dialog_new();
  gtk_window_set_transient_for(GTK_WINDOW(child), GTK_WINDOW(dialog));
  g_signal_connect(child, "response", G_CALLBACK(Cancelled), GINT_TO_POINTER(1));
  g_signal_connect(dialog, "response", G_CALLBACK(Cancelled), GINT_TO_POINTER(2));
  gtk_widget_show(dialog);
  gtk_widget_show(child);
  g_assert_null(webview_print::Begin(other));
  g_assert_null(webview_print::Prepare(web, op, Failed));
  auto *second = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  g_assert_nonnull(webview_print::Begin(second));
  webview_print::Cancel(other);
  g_assert_cmpint(responses, ==, 0);
  webview_print::Cancel(view);
  g_assert_cmpint(responses, ==, 2);
  gtk_widget_destroy(child);
  gtk_widget_destroy(dialog);
  g_assert_cmpint(failures, ==, 0);
  // No "finished" is emitted on cancellation.
  g_assert_nonnull(webview_print::Begin(other));
  g_autoptr(GError) error = g_error_new_literal(G_IO_ERROR, G_IO_ERROR_FAILED,
                                                 "private file path");
  g_signal_emit_by_name(op, "failed", error);
  g_signal_emit_by_name(op, "finished");
  g_assert_cmpint(failures, ==, 1);
  gtk_widget_destroy(second);
  gtk_widget_destroy(window);
  return 0;
}
