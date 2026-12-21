#pragma once

#include <webkit2/webkit2.h>

namespace preview_scheme {
// Register before loading the portal so its web process knows the scheme.
void Register(WebKitWebContext *context);
bool Bind(WebKitWebView *view, const char *url);
void LoadChanged(WebKitWebView *view, WebKitLoadEvent event);
void Clear(WebKitWebView *view);
} // namespace preview_scheme
