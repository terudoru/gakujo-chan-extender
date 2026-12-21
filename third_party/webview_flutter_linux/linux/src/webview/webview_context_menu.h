#ifndef WEBVIEW_ALL_LINUX_WEBVIEW_CONTEXT_MENU_H_
#define WEBVIEW_ALL_LINUX_WEBVIEW_CONTEXT_MENU_H_

#include <webkit2/webkit2.h>

// More Better Gakujo patch: downloads must go through the app's handling.
inline void remove_unmanaged_download_items(WebKitContextMenu *menu) {
  bool previous_is_separator = true;
  for (GList *link = webkit_context_menu_get_items(menu); link != nullptr;) {
    auto *item = WEBKIT_CONTEXT_MENU_ITEM(link->data);
    // Removing an item also frees its list node.
    link = link->next;
    switch (webkit_context_menu_item_get_stock_action(item)) {
    case WEBKIT_CONTEXT_MENU_ACTION_DOWNLOAD_LINK_TO_DISK:
    case WEBKIT_CONTEXT_MENU_ACTION_DOWNLOAD_IMAGE_TO_DISK:
    case WEBKIT_CONTEXT_MENU_ACTION_DOWNLOAD_VIDEO_TO_DISK:
    case WEBKIT_CONTEXT_MENU_ACTION_DOWNLOAD_AUDIO_TO_DISK:
      webkit_context_menu_remove(menu, item);
      continue;
    default:
      break;
    }

    const bool is_separator = webkit_context_menu_item_is_separator(item);
    if (is_separator && previous_is_separator) {
      webkit_context_menu_remove(menu, item);
      continue;
    }
    previous_is_separator = is_separator;
  }

  WebKitContextMenuItem *last = webkit_context_menu_last(menu);
  if (last != nullptr && webkit_context_menu_item_is_separator(last)) {
    webkit_context_menu_remove(menu, last);
  }
}

// The portal tracks virtual history (previews and retained pages) that
// WebKit's stock actions cannot see. Preserve every other item in place.
inline void replace_page_menu_actions(WebKitContextMenu *menu, GObject *target,
                                      GCallback activate, bool back,
                                      bool forward) {
  const guint count = webkit_context_menu_get_n_items(menu);
  for (guint index = 0; index < count; ++index) {
    auto *item = webkit_context_menu_get_item_at_position(menu, index);
    const char *name;
    const char *label;
    bool enabled;
    switch (webkit_context_menu_item_get_stock_action(item)) {
    case WEBKIT_CONTEXT_MENU_ACTION_GO_BACK:
      name = "mbg-back";
      label = "戻る(_B)";
      enabled = back;
      break;
    case WEBKIT_CONTEXT_MENU_ACTION_GO_FORWARD:
      name = "mbg-forward";
      label = "進む(_F)";
      enabled = forward;
      break;
    case WEBKIT_CONTEXT_MENU_ACTION_RELOAD:
      name = "mbg-reload";
      label = "再読み込み(_R)";
      enabled = g_action_get_enabled(webkit_context_menu_item_get_gaction(item));
      break;
    default:
      continue;
    }
    g_autoptr(GSimpleAction) action = g_simple_action_new(name, nullptr);
    g_simple_action_set_enabled(action, enabled);
    g_signal_connect_object(action, "activate", activate, target,
                            static_cast<GConnectFlags>(0));
    webkit_context_menu_remove(menu, item);
    webkit_context_menu_insert(menu, webkit_context_menu_item_new_from_gaction(
                                         G_ACTION(action), label, nullptr),
                               index);
  }
}

#endif  // WEBVIEW_ALL_LINUX_WEBVIEW_CONTEXT_MENU_H_
