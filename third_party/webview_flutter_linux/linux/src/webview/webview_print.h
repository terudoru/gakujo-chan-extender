#pragma once

#include <webkit2/webkit2.h>

namespace webview_print {

// AppRun must work from the WebKit helper directory. GTK otherwise offers a
// temporary (or read-only) path there when no XDG Documents folder is set.
inline void PrepareOutput(WebKitPrintOperation *operation) {
  if (!g_getenv("MBG_APPIMAGE_CWD")) return;
  // Load only backends packaged against this GTK, even on an LPR-only host.
  if (auto *gtk = gtk_settings_get_default()) {
    g_object_set(gtk, "gtk-print-backends", "file,cups", nullptr);
  }
  auto *settings = webkit_print_operation_get_print_settings(operation);
  if (settings &&
      (gtk_print_settings_has_key(settings, GTK_PRINT_SETTINGS_OUTPUT_URI) ||
       gtk_print_settings_has_key(settings, GTK_PRINT_SETTINGS_OUTPUT_DIR))) {
    return;
  }
  const char *dir = g_get_user_special_dir(G_USER_DIRECTORY_DOCUMENTS);
  if (!dir || !g_file_test(dir, G_FILE_TEST_IS_DIR)) dir = g_get_home_dir();
  g_autoptr(GtkPrintSettings) copy =
      settings ? gtk_print_settings_copy(settings) : gtk_print_settings_new();
  gtk_print_settings_set(copy, GTK_PRINT_SETTINGS_OUTPUT_DIR, dir);
  webkit_print_operation_set_print_settings(operation, copy);
}

// The page route runs its own nested loop after the print signal returns.
// Cancellation does not emit "finished", so only a live dialog blocks a
// second request. The window's owner tag is used for identity only.
constexpr char kOwner[] = "mbg-print-owner";

inline GtkDialog *FindDialog(GtkWindow *parent, GType type) {
  if (!type) return nullptr;
  g_autoptr(GList) windows = gtk_window_list_toplevels();
  for (auto *item = windows; item; item = item->next) {
    auto *window = GTK_WINDOW(item->data);
    if (G_TYPE_CHECK_INSTANCE_TYPE(window, type) &&
        gtk_widget_get_visible(GTK_WIDGET(window)) &&
        gtk_window_get_transient_for(window) == parent) {
      return GTK_DIALOG(window);
    }
  }
  return nullptr;
}

inline GtkDialog *PrintDialog(GtkWindow *parent) {
  return FindDialog(parent, g_type_from_name("GtkPrintUnixDialog"));
}

inline GtkWindow *Begin(GtkWidget *view) {
  auto *top = gtk_widget_get_toplevel(view);
  if (!GTK_IS_WINDOW(top) || PrintDialog(GTK_WINDOW(top))) return nullptr;
  g_object_set_data(G_OBJECT(top), kOwner, view);
  return GTK_WINDOW(top);
}

using FailedCallback = void (*)(WebKitPrintOperation *, GError *, WebKitWebView *);

inline GtkWindow *Prepare(WebKitWebView *view, WebKitPrintOperation *operation,
                          FailedCallback failed) {
  auto *parent = Begin(GTK_WIDGET(view));
  if (!parent) return nullptr;
  PrepareOutput(operation);
  g_signal_connect_object(operation, "failed", G_CALLBACK(failed), view,
                          GConnectFlags(0));
  return parent;
}

inline void CancelDialog(GtkDialog *dialog) {
  // A file chooser or replace confirmation has its own gtk_dialog_run().
  // Let the caller unwind each loop and destroy its own dialog.
  if (auto *child = FindDialog(GTK_WINDOW(dialog), GTK_TYPE_DIALOG)) {
    CancelDialog(child);
  }
  gtk_dialog_response(dialog, GTK_RESPONSE_CANCEL);
}

inline void Cancel(GtkWidget *view) {
  auto *top = gtk_widget_get_toplevel(view);
  if (g_object_get_data(G_OBJECT(top), kOwner) != view) return;
  g_object_set_data(G_OBJECT(top), kOwner, nullptr);
  if (auto *dialog = PrintDialog(GTK_WINDOW(top))) CancelDialog(dialog);
}

}  // namespace webview_print
