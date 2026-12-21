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

}  // namespace webview_print
