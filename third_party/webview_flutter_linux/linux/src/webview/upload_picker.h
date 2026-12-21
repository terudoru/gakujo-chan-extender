#ifndef WEBVIEW_UPLOAD_PICKER_H_
#define WEBVIEW_UPLOAD_PICKER_H_

#include "file_chooser_dialog.h"

#include <glib/gstdio.h>
#include <webkit2/webkit2.h>

#include <functional>
#include <utility>
#include <vector>

namespace upload_picker {
constexpr char kFolder[] = "mbg-upload-folder";
constexpr char kDialog[] = "mbg-upload-dialog";

// A single dialog per parent window. Only the requesting view can cancel it.
struct Pending {
  GtkWidget *view;
  GtkWindow *parent;
  std::function<void(const gchar *const *)> answer;
};

inline bool Usable(const gchar *folder) {
  return folder && g_file_test(folder, G_FILE_TEST_IS_DIR) &&
         g_access(folder, R_OK | X_OK) == 0;
}

inline void Cancel(GtkWidget *view, bool forget = false) {
  if (forget) g_object_set_data(G_OBJECT(view), kFolder, nullptr);
  auto *dialog = static_cast<GtkWidget *>(g_object_get_data(G_OBJECT(view), kDialog));
  if (dialog) gtk_widget_destroy(dialog);
}

inline void Destroyed(GtkWidget *, Pending *pending) {
  g_object_set_data(G_OBJECT(pending->view), kDialog, nullptr);
  g_object_set_data(G_OBJECT(pending->parent), kDialog, nullptr);
  if (pending->answer) pending->answer(nullptr);
  delete pending;
}

inline void Respond(GtkDialog *dialog, gint response, Pending *pending) {
  if (response != GTK_RESPONSE_ACCEPT) {
    gtk_widget_destroy(GTK_WIDGET(dialog));
    return;
  }
  GSList *paths = gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(dialog));
  std::vector<const gchar *> files;
  for (auto *node = paths; node; node = node->next) {
    auto *path = static_cast<const gchar *>(node->data);
    if (!g_utf8_validate(path, -1, nullptr)) {
      g_slist_free_full(paths, g_free);
      gtk_file_chooser_unselect_all(GTK_FILE_CHOOSER(dialog));
      gtk_window_set_title(GTK_WINDOW(dialog), "ファイル名を読み取れません。別のファイルを選択");
      return;
    }
    files.push_back(path);
  }
  if (files.empty()) return;
  g_object_set_data_full(G_OBJECT(pending->view), kFolder,
                         g_path_get_dirname(files.front()), g_free);
  files.push_back(nullptr);
  // Unlink before handing control back to WebKit, including on cancellation.
  auto answer = std::exchange(pending->answer, nullptr);
  gtk_widget_destroy(GTK_WIDGET(dialog));
  answer(files.data());
  g_slist_free_full(paths, g_free);
}

inline void Open(GtkWidget *view, bool multiple, GtkFileFilter *filter,
                 const gchar *const *selected,
                 std::function<void(const gchar *const *)> answer) {
  auto *top = gtk_widget_get_toplevel(view);
  if (!GTK_IS_WINDOW(top) || gtk_widget_in_destruction(top) ||
      g_object_get_data(G_OBJECT(top), kDialog) ||
      g_object_get_data(G_OBJECT(view), kDialog)) {
    answer(nullptr);
    return;
  }
  auto *parent = GTK_WINDOW(top);
  auto *dialog = gtk_file_chooser_dialog_new(
      "ファイルを選択", parent, GTK_FILE_CHOOSER_ACTION_OPEN, "キャンセル",
      GTK_RESPONSE_CANCEL, "開く", GTK_RESPONSE_ACCEPT, nullptr);
  auto *pending = new Pending{view, parent, std::move(answer)};
  g_object_set_data(G_OBJECT(view), kDialog, dialog);
  g_object_set_data(G_OBJECT(parent), kDialog, dialog);
  g_signal_connect_object(view, "destroy", G_CALLBACK(gtk_widget_destroy),
                          dialog, G_CONNECT_SWAPPED);
  g_signal_connect(dialog, "destroy", G_CALLBACK(Destroyed), pending);
  g_signal_connect(dialog, "response", G_CALLBACK(Respond), pending);
  gtk_window_set_destroy_with_parent(GTK_WINDOW(dialog), TRUE);
  gtk_window_set_modal(GTK_WINDOW(dialog), TRUE);
  gtk_dialog_set_default_response(GTK_DIALOG(dialog), GTK_RESPONSE_ACCEPT);

  auto *chooser = GTK_FILE_CHOOSER(dialog);
  gtk_file_chooser_set_select_multiple(chooser, multiple);
  if (filter) {
    gtk_file_filter_set_name(filter, "指定されたファイル");
    gtk_file_chooser_add_filter(chooser, filter);
    auto *all = gtk_file_filter_new();
    gtk_file_filter_set_name(all, "すべてのファイル");
    gtk_file_filter_add_pattern(all, "*");
    gtk_file_chooser_add_filter(chooser, all);
  }
  g_autofree gchar *previous =
      selected && *selected ? g_path_get_dirname(*selected) : nullptr;
  const auto *folder = static_cast<const gchar *>(
      g_object_get_data(G_OBJECT(view), kFolder));
  if (Usable(previous)) {
    gtk_file_chooser_set_current_folder(chooser, previous);
    for (auto *path = selected; *path; ++path) {
      if (g_file_test(*path, G_FILE_TEST_IS_REGULAR))
        gtk_file_chooser_select_filename(chooser, *path);
    }
  } else {
    if (!Usable(folder)) folder = g_get_user_special_dir(G_USER_DIRECTORY_DOWNLOAD);
    if (Usable(folder)) gtk_file_chooser_set_current_folder(chooser, folder);
  }
  g_signal_connect(dialog, "map", G_CALLBACK(fit_file_chooser_to_parent_monitor),
                   parent);
  fit_file_chooser_to_parent_monitor(dialog, parent);
  gtk_widget_show(dialog);
}

inline gboolean Run(WebKitWebView *view, WebKitFileChooserRequest *request,
                    gpointer) {
  g_object_ref(request);
  Open(GTK_WIDGET(view), webkit_file_chooser_request_get_select_multiple(request),
       webkit_file_chooser_request_get_mime_types_filter(request),
       webkit_file_chooser_request_get_selected_files(request),
       [request](const gchar *const *files) {
         if (files)
           webkit_file_chooser_request_select_files(request, files);
         else
           webkit_file_chooser_request_cancel(request);
         g_object_unref(request);
       });
  return TRUE;
}
}  // namespace upload_picker
#endif  // WEBVIEW_UPLOAD_PICKER_H_
