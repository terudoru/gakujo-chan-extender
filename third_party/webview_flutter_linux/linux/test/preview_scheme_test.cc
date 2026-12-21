#include "webview/preview_scheme.h"

#include <cstring>
#include <string>

namespace {
constexpr char kToken[] = "0123456789012345678901234567890123456789_-a";
int hits = 0;
SoupServerMessage *paused = nullptr;

void Serve(SoupServer *, SoupServerMessage *message, const char *path,
           GHashTable *, gpointer) {
  ++hits;
  g_assert_cmpstr(soup_server_message_get_method(message), ==, "GET");
  auto *headers = soup_server_message_get_response_headers(message);
  soup_message_headers_replace(headers, "Access-Control-Allow-Origin", "*");
  soup_message_headers_replace(headers, "X-Private", "not forwarded");
  soup_message_headers_replace(headers, "Content-Security-Policy",
                               "default-src 'none'; script-src mbg-preview:");
  soup_server_message_set_status(message, 200, nullptr);
  const bool html = g_str_has_suffix(path, "/index.html");
  if (g_str_has_suffix(path, "/hold.js")) {
    paused = SOUP_SERVER_MESSAGE(g_object_ref(message));
    soup_server_message_pause(message);
  }
  const char *body = html
      ? "<script>parent.postMessage('unsafe','*')</script>"
        "<script type=module src='preview.js'></script>"
      : "parent.postMessage('ready','*')";
  soup_server_message_set_response(message, html ? "text/html" : "application/javascript",
                                   SOUP_MEMORY_STATIC, body, strlen(body));
}

template <typename Predicate> void WaitFor(Predicate done) {
  const auto limit = g_get_monotonic_time() + 15000000;
  while (!done() && g_get_monotonic_time() < limit) {
    g_main_context_iteration(nullptr, FALSE);
    g_usleep(1000);
  }
  g_assert_true(done());
}

void Run() {
  g_autoptr(SoupServer) server = soup_server_new(nullptr, nullptr);
  soup_server_add_handler(server, nullptr, Serve, nullptr, nullptr);
  g_assert_true(soup_server_listen_local(server, 0, SOUP_SERVER_LISTEN_IPV4_ONLY, nullptr));
  auto *uris = soup_server_get_uris(server);
  auto port = std::to_string(g_uri_get_port(static_cast<GUri *>(uris->data)));
  g_slist_free_full(uris, reinterpret_cast<GDestroyNotify>(g_uri_unref));
  std::string local = "http://127.0.0.1:" + port + "/" + kToken + "/index.html";
  std::string base = "mbg-preview://127.0.0.1:" + port + "/" + kToken + "/";
  g_autoptr(WebKitWebContext) context = webkit_web_context_new_ephemeral();
  preview_scheme::Register(context);
  preview_scheme::Register(context);
  auto *view = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  g_object_ref_sink(view);
  for (const auto &invalid : {local + "?", local + "#x", "https" + local.substr(4),
                              local.substr(0, local.size()-1),
                              std::string("http://127.0.0.1:65536/") + kToken + "/index.html"}) {
    g_assert_false(preview_scheme::Bind(view, invalid.c_str()));
  }
  g_assert_true(preview_scheme::Bind(view, local.c_str()));
  std::string page = R"(<script>
  const base = ')" + base + R"(';
  onmessage=async e=>{
    if (e.data!=='ready') {document.title='bad';return;}
    if (document.title==='bad') return;
    const response=await fetch(base+'preview.js');
    if(response.headers.get('X-Private'))return;
    for(const suffix of ['?x','%2f','/../invalid%2f.js']){
      if(await fetch(base+'preview.js'+suffix).then(()=>true,()=>false))return;
    }
    for(const wrong of [base.replace(/:\d+\//,':1/'),base.replace('/0123','/1123'),
                        base.replace('127.0.0.1','localhost')]){
      if(await fetch(wrong+'preview.js').then(()=>true,()=>false))return;
    }
    for(const body of ['no',new Uint8Array(2),new Blob(['no'])]){
      if(await fetch(base+'preview.js',{method:'POST',body}).then(()=>true,()=>false))return;
    }
    document.title='pass';
    fetch(base+'hold.js').catch(()=>document.title='cancelled');
  };
  </script><iframe sandbox='allow-scripts' src=')" + base + "index.html'></iframe>";
  webkit_web_view_load_html(view, page.c_str(), "https://example.invalid/");
  WaitFor([&] { return paused && !g_strcmp0(webkit_web_view_get_title(view), "pass"); });
  g_assert_cmpint(hits, ==, 4);
  preview_scheme::Clear(view);
  WaitFor([&] { return !g_strcmp0(webkit_web_view_get_title(view), "cancelled"); });
  soup_server_message_unpause(paused);
  g_clear_object(&paused);
  const std::string check = "<script>fetch('" + base +
      "preview.js').then(()=>document.title='unexpected',()=>document.title='denied')</script>";
  auto *other = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  g_object_ref_sink(other);
  g_assert_true(preview_scheme::Bind(view, local.c_str()));
  webkit_web_view_load_html(other, check.c_str(), "https://example.invalid/");
  WaitFor([&] { return !g_strcmp0(webkit_web_view_get_title(other), "denied"); });
  g_assert_cmpint(hits, ==, 4);
  gtk_widget_destroy(GTK_WIDGET(other));
  g_object_unref(other);
  gtk_widget_destroy(GTK_WIDGET(view));
  g_object_unref(view);
}
} // namespace

int main(int argc, char **argv) {
  if (!gtk_init_check(&argc, &argv)) return 77;
  Run();
  return 0;
}
