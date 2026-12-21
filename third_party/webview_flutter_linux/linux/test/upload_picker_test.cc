#include "../src/webview/upload_picker.h"

using namespace upload_picker;

static GtkWidget *Dialog(GtkWidget *view) {
  return static_cast<GtkWidget *>(g_object_get_data(G_OBJECT(view), kDialog));
}

int main(int argc, char **argv) {
  if (!gtk_init_check(&argc, &argv)) return 77;
  auto *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  auto *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_container_add(GTK_CONTAINER(window), box);
  auto *first = gtk_label_new(nullptr);
  auto *second = gtk_label_new(nullptr);
  gtk_container_add(GTK_CONTAINER(box), first);
  gtk_container_add(GTK_CONTAINER(box), second);
  gtk_widget_show_all(window);
  g_autofree gchar *folder = g_dir_make_tmp("mbg-picker-XXXXXX", nullptr);
  g_assert_true(Usable(folder));
  g_object_set_data_full(G_OBJECT(first), kFolder, g_strdup(folder), g_free);
  int cancelled = 0;
  auto cancel = [&](const gchar *const *files) {
    g_assert_null(files);
    ++cancelled;
  };
  auto *filter = gtk_file_filter_new();
  gtk_file_filter_add_mime_type(filter, "image/png");
  Open(first, true, filter, nullptr, cancel);
  auto *chooser = GTK_FILE_CHOOSER(Dialog(first));
  g_assert_true(gtk_file_chooser_get_select_multiple(chooser));
  g_assert_true(gtk_file_chooser_get_filter(chooser) == filter);
  g_autoptr(GSList) filters = gtk_file_chooser_list_filters(chooser);
  g_assert_cmpuint(g_slist_length(filters), ==, 2);
  g_assert_cmpstr(gtk_file_filter_get_name(GTK_FILE_FILTER(filters->next->data)),
                  ==, "すべてのファイル");
  Open(second, false, nullptr, nullptr, cancel);
  g_assert_cmpint(cancelled, ==, 1);
  g_assert_null(Dialog(second));
  Cancel(second, true);
  g_assert_nonnull(Dialog(first));
  gtk_dialog_response(GTK_DIALOG(Dialog(first)), GTK_RESPONSE_CANCEL);
  g_assert_cmpint(cancelled, ==, 2);
  g_assert_nonnull(g_object_get_data(G_OBJECT(first), kFolder));

  g_assert_cmpint(g_rmdir(folder), ==, 0);
  g_assert_false(Usable(folder));
  Open(first, false, nullptr, nullptr, cancel);
  g_assert_false(gtk_file_chooser_get_select_multiple(GTK_FILE_CHOOSER(Dialog(first))));
  // Signing out while the chooser is open cancels once and forgets the folder.
  Cancel(first, true);
  Cancel(first, true);
  g_assert_cmpint(cancelled, ==, 3);
  g_assert_null(Dialog(first));
  g_assert_null(g_object_get_data(G_OBJECT(first), kFolder));
  Open(first, false, nullptr, nullptr, cancel);
  gtk_widget_destroy(first);
  g_assert_cmpint(cancelled, ==, 4);
  Open(second, false, nullptr, nullptr, cancel);
  gtk_widget_destroy(window);
  g_assert_cmpint(cancelled, ==, 5);
  return 0;
}
