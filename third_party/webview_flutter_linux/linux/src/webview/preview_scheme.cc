#include "webview/preview_scheme.h"

#include <cstring>
#include <memory>
#include <string>

namespace preview_scheme {
namespace {
constexpr char kScheme[] = "mbg-preview";
constexpr char kBinding[] = "mbg-preview-binding";

struct Binding {
  explicit Binding(const char *url) {
    base = std::string(url, strlen(url) - strlen("index.html"));
    prefix = kScheme + base.substr(strlen("http"));
    session = soup_session_new();
    soup_session_set_proxy_resolver(session, nullptr);
    soup_session_set_timeout(session, 30);
  }
  ~Binding() {
    g_cancellable_cancel(cancel);
    soup_session_abort(session);
    g_object_unref(session);
    g_object_unref(cancel);
  }
  std::string base;
  std::string prefix;
  SoupSession *session;
  GCancellable *cancel = g_cancellable_new();
};

struct Pending {
  WebKitURISchemeRequest *request;
  SoupMessage *message;
  GCancellable *cancel;
  ~Pending() {
    g_object_unref(request);
    g_object_unref(message);
    g_object_unref(cancel);
  }
};

void Refuse(WebKitURISchemeRequest *request) {
  g_autoptr(GError) error = g_error_new_literal(
      G_IO_ERROR, G_IO_ERROR_PERMISSION_DENIED, "Preview resource unavailable");
  webkit_uri_scheme_request_finish_error(request, error);
}

void Ready(GObject *source, GAsyncResult *result, gpointer data) {
  std::unique_ptr<Pending> pending(static_cast<Pending *>(data));
  g_autoptr(GInputStream) stream =
      soup_session_send_finish(SOUP_SESSION(source), result, nullptr);
  auto *message = pending->message;
  auto *headers = soup_message_get_response_headers(message);
  const auto status = soup_message_get_status(message);
  const char *type = soup_message_headers_get_one(headers, "Content-Type");
  const char *csp = soup_message_headers_get_one(headers, "Content-Security-Policy");
  if (!stream || g_cancellable_is_cancelled(pending->cancel) ||
      status != SOUP_STATUS_OK || !type || !csp) {
    Refuse(pending->request);
    return;
  }
  const auto length = soup_message_headers_get_content_length(headers);
  g_autoptr(WebKitURISchemeResponse) response =
      webkit_uri_scheme_response_new(stream, length);
  auto *out = soup_message_headers_new(SOUP_MESSAGE_HEADERS_RESPONSE);
  for (const char *key : {"Content-Type", "Content-Length", "Cache-Control",
                          "Content-Security-Policy", "X-Content-Type-Options",
                          "Access-Control-Allow-Origin"}) {
    const char *value = soup_message_headers_get_one(headers, key);
    if (value) soup_message_headers_replace(out, key, value);
  }
  webkit_uri_scheme_response_set_status(response, status, nullptr);
  webkit_uri_scheme_response_set_content_type(response, type);
  webkit_uri_scheme_response_set_http_headers(response, out); // takes ownership
  webkit_uri_scheme_request_finish_with_response(pending->request, response);
}

void Handle(WebKitURISchemeRequest *request, gpointer) {
  // Never access a request body. WebKitGTK cannot safely read Blob bodies
  // on custom schemes. Viewer actions use the app's guarded script channel.
  if (g_strcmp0(webkit_uri_scheme_request_get_http_method(request), "GET")) {
    Refuse(request);
    return;
  }
  auto *view = webkit_uri_scheme_request_get_web_view(request);
  auto *binding = view ? static_cast<Binding *>(
      g_object_get_data(G_OBJECT(view), kBinding)) : nullptr;
  const char *uri = webkit_uri_scheme_request_get_uri(request);
  if (!binding || !uri || !g_str_has_prefix(uri, binding->prefix.c_str())) {
    Refuse(request);
    return;
  }
  const char *name = uri + binding->prefix.size();
  // Only simple asset names. Dart applies the exact resource allowlist.
  if (!g_regex_match_simple("\\A[[:alnum:]_-]+(/[[:alnum:]_-]+)*\\.[a-z]+\\z",
                            name, G_REGEX_RAW, GRegexMatchFlags{})) {
    Refuse(request);
    return;
  }
  auto *message = soup_message_new("GET", (binding->base + name).c_str());
  soup_message_add_flags(message, SOUP_MESSAGE_NO_REDIRECT);
  soup_message_add_flags(message, SOUP_MESSAGE_DO_NOT_USE_AUTH_CACHE);
  auto *pending = new Pending{WEBKIT_URI_SCHEME_REQUEST(g_object_ref(request)),
                              message, G_CANCELLABLE(g_object_ref(binding->cancel))};
  soup_session_send_async(binding->session, message, G_PRIORITY_DEFAULT,
                          pending->cancel, Ready, pending);
}
} // namespace

void Register(WebKitWebContext *context) {
  if (g_object_get_data(G_OBJECT(context), kScheme)) return;
  auto *security = webkit_web_context_get_security_manager(context);
  webkit_security_manager_register_uri_scheme_as_secure(security, kScheme);
  webkit_security_manager_register_uri_scheme_as_cors_enabled(security, kScheme);
  webkit_web_context_register_uri_scheme(context, kScheme, Handle, nullptr, nullptr);
  g_object_set_data(G_OBJECT(context), kScheme, GINT_TO_POINTER(1));
}

bool Bind(WebKitWebView *view, const char *url) {
  if (!view || !url ||
      !g_regex_match_simple("\\Ahttp://127\\.0\\.0\\.1:[1-9][0-9]{0,4}/[a-zA-Z0-9_-]{43}/index\\.html\\z",
                            url, G_REGEX_RAW, GRegexMatchFlags{}) ||
      g_ascii_strtoull(url + strlen("http://127.0.0.1:"), nullptr, 10) > 65535) {
    return false;
  }
  auto *existing = static_cast<Binding *>(g_object_get_data(G_OBJECT(view), kBinding));
  if (existing) return existing->base + "index.html" == url;
  g_object_set_data_full(G_OBJECT(view), kBinding, new Binding(url),
                         [](gpointer p) { delete static_cast<Binding *>(p); });
  return true;
}

void LoadChanged(WebKitWebView *view, WebKitLoadEvent event) {
  // A failed load or a download keeps the original portal document alive.
  if (event == WEBKIT_LOAD_COMMITTED) Clear(view);
}

void Clear(WebKitWebView *view) {
  g_object_set_data(G_OBJECT(view), kBinding, nullptr);
}
} // namespace preview_scheme
