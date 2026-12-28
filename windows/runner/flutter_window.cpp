#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <windows.h>
#include <commctrl.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.UI.Notifications.h>

#include <exception>
#include <limits>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <variant>

#include "app_identity.h"
#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

namespace {

constexpr UINT kFirstDeadlineNotificationId = 2;
constexpr UINT kDeadlineNotificationCallbackMessage = WM_APP + 1;
constexpr UINT_PTR kAppUpdateTimer = 1;
UINT next_deadline_notification_id = kFirstDeadlineNotificationId;
std::map<UINT, std::string> deadline_notification_urls;
using NotificationResult = flutter::MethodResult<flutter::EncodableValue>;
std::map<UINT, std::unique_ptr<NotificationResult>> pending_balloon_results;

void CompleteBalloonResult(HWND hwnd, UINT id, bool shown) {
  const auto entry = pending_balloon_results.find(id);
  if (entry == pending_balloon_results.end()) return;
  auto result = std::move(entry->second);
  pending_balloon_results.erase(entry);
  KillTimer(hwnd, id);
  result->Success(flutter::EncodableValue(shown));
}

constexpr bool IsDeadlineNotificationDismissed(UINT callback_message) {
  return callback_message == NIN_BALLOONTIMEOUT ||
         callback_message == NIN_BALLOONHIDE;
}

static_assert(IsDeadlineNotificationDismissed(NIN_BALLOONTIMEOUT));
static_assert(IsDeadlineNotificationDismissed(NIN_BALLOONHIDE));
static_assert(!IsDeadlineNotificationDismissed(NIN_BALLOONSHOW));

std::optional<UINT> NextDeadlineNotificationId() {
  const UINT first_candidate = next_deadline_notification_id;
  do {
    const UINT candidate = next_deadline_notification_id;
    next_deadline_notification_id =
        candidate == (std::numeric_limits<UINT>::max)()
            ? kFirstDeadlineNotificationId
            : candidate + 1;
    if (deadline_notification_urls.find(candidate) ==
        deadline_notification_urls.end()) {
      return candidate;
    }
  } while (next_deadline_notification_id != first_candidate);

  return std::nullopt;
}

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) {
    return std::wstring();
  }
  int size = MultiByteToWideChar(CP_UTF8, 0, value.c_str(), -1, nullptr, 0);
  if (size <= 0) {
    return std::wstring(value.begin(), value.end());
  }
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, value.c_str(), -1, wide.data(), size);
  if (!wide.empty() && wide.back() == L'\0') {
    wide.pop_back();
  }
  return wide;
}

std::string StringArg(
    const flutter::EncodableMap& args,
    const char* key,
    const char* fallback) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  if (const auto* value = std::get_if<std::string>(&it->second)) {
    return value->empty() ? fallback : *value;
  }
  return fallback;
}

using winrt::Windows::UI::Notifications::NotificationSetting;

bool NotificationsAllowed(NotificationSetting setting) {
  // An unpackaged launch can lack a toast registration and still use balloons.
  return setting == NotificationSetting::Enabled ||
         setting == NotificationSetting::DisabledByManifest;
}

bool NotificationsAllowed() {
  try {
    using winrt::Windows::UI::Notifications::ToastNotificationManager;
    const auto notifier =
        ToastNotificationManager::CreateToastNotifier(kAppUserModelId);
    return NotificationsAllowed(notifier.Setting());
  } catch (const winrt::hresult_error&) {
    return true;
  } catch (const std::exception&) {
    return true;
  }
}

void CopyWideString(wchar_t* destination,
                    size_t destination_count,
                    const std::wstring& value) {
  if (destination_count == 0) {
    return;
  }
  size_t length = value.size();
  if (length >= destination_count) {
    length = destination_count - 1;
  }
  if (length > 0 && value[length - 1] >= 0xD800 &&
      value[length - 1] <= 0xDBFF) {
    --length;
  }
  wcsncpy_s(destination, destination_count, value.c_str(), length);
}

bool ShowDeadlineToast(const std::wstring& title,
                       const std::wstring& body,
                       const std::string& url,
                       bool& blocked) {
  try {
    using winrt::Windows::Data::Xml::Dom::XmlDocument;
    using winrt::Windows::UI::Notifications::ToastNotification;
    using winrt::Windows::UI::Notifications::ToastNotificationManager;

    XmlDocument document;
    document.LoadXml(L"<toast activationType='protocol'><visual>"
                     L"<binding template='ToastGeneric'>"
                     L"<text/><text/></binding></visual></toast>");
    document.DocumentElement().SetAttribute(
        L"launch", Utf8ToWide(DeadlineNotificationActivationUrl(url)));
    const auto text_nodes = document.GetElementsByTagName(L"text");
    text_nodes.Item(0).AppendChild(document.CreateTextNode(title));
    text_nodes.Item(1).AppendChild(document.CreateTextNode(body));

    const auto notifier =
        ToastNotificationManager::CreateToastNotifier(kAppUserModelId);
    const auto setting = notifier.Setting();
    if (setting != NotificationSetting::Enabled) {
      blocked = !NotificationsAllowed(setting);
      return false;
    }
    ToastNotification toast(document);
    notifier.Show(toast);
    return true;
  } catch (const winrt::hresult_error&) {
    return false;
  } catch (const std::exception&) {
    return false;
  }
}

void DeleteDeadlineNotification(HWND hwnd, UINT notification_id);

bool ShowDeadlineNotification(HWND hwnd,
                              const std::wstring& title,
                              const std::wstring& body,
                              const std::string& url,
                              std::unique_ptr<NotificationResult>& result) {
  const std::optional<UINT> notification_id = NextDeadlineNotificationId();
  if (!notification_id) {
    return false;
  }

  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(NOTIFYICONDATAW);
  data.hWnd = hwnd;
  data.uID = *notification_id;
  data.uFlags = NIF_ICON | NIF_TIP | NIF_INFO | NIF_MESSAGE;
  data.uCallbackMessage = kDeadlineNotificationCallbackMessage;
  // Show the app's own icon so the tray entry and toast are recognizable.
  data.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  if (!data.hIcon) {
    data.hIcon = LoadIcon(nullptr, IDI_INFORMATION);
  }
  CopyWideString(data.szTip, ARRAYSIZE(data.szTip), L"More Better Gakujo");
  CopyWideString(data.szInfoTitle, ARRAYSIZE(data.szInfoTitle), title);
  CopyWideString(data.szInfo, ARRAYSIZE(data.szInfo), body);
  data.dwInfoFlags = NIIF_INFO | NIIF_RESPECT_QUIET_TIME;

  BOOL notification_shown = Shell_NotifyIconW(NIM_MODIFY, &data);
  if (!notification_shown) {
    notification_shown = Shell_NotifyIconW(NIM_ADD, &data);
  }
  if (notification_shown) {
    deadline_notification_urls[*notification_id] = url;
    // The taskbar may add the icon without presenting its balloon.
    if (SetTimer(hwnd, *notification_id, 30000, nullptr) != 0) {
      pending_balloon_results[*notification_id] = std::move(result);
      return true;
    }
    DeleteDeadlineNotification(hwnd, *notification_id);
  }

  return false;
}

void DeleteDeadlineNotification(HWND hwnd, UINT notification_id) {
  CompleteBalloonResult(hwnd, notification_id, false);
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(NOTIFYICONDATAW);
  data.hWnd = hwnd;
  data.uID = notification_id;
  Shell_NotifyIconW(NIM_DELETE, &data);
  deadline_notification_urls.erase(notification_id);
}

void DeleteAllDeadlineNotifications(HWND hwnd) {
  while (!deadline_notification_urls.empty()) {
    const UINT notification_id = deadline_notification_urls.begin()->first;
    DeleteDeadlineNotification(hwnd, notification_id);
  }
}

// Flutter crashes when UI Automation asks a view that is being destroyed for
// its accessibility root, so the question must not reach it.
LRESULT CALLBACK IgnoreAccessibilityRequests(HWND hwnd, UINT message,
                                             WPARAM wparam, LPARAM lparam,
                                             UINT_PTR id, DWORD_PTR) {
  if (message == WM_GETOBJECT) {
    return 0;
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, IgnoreAccessibilityRequests, id);
  }
  return DefSubclassProc(hwnd, message, wparam, lparam);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::string pending_notification_url)
    : project_(project),
      pending_notification_url_(std::move(pending_notification_url)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  auto notifications_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "net.yoshida.morebettergakujo/notifications",
          &flutter::StandardMethodCodec::GetInstance());
  notifications_channel->SetMethodCallHandler(
      [this, hwnd = GetHandle()](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() == "requestPermission" ||
            call.method_name() == "checkPermission") {
          result->Success(flutter::EncodableValue(NotificationsAllowed()));
          return;
        }
        if (call.method_name() == "openNotificationSettings") {
          const auto opened = ShellExecuteW(
              hwnd, L"open", L"ms-settings:notifications", nullptr, nullptr,
              SW_SHOWNORMAL);
          result->Success(flutter::EncodableValue(
              reinterpret_cast<INT_PTR>(opened) > 32));
          return;
        }
        if (call.method_name() == "notifyDeadline") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          std::string title = "課題期限";
          std::string body = "提出期限を検出しました";
          std::string url;
          if (args) {
            title = StringArg(*args, "title", title.c_str());
            body = StringArg(*args, "body", body.c_str());
            url = StringArg(*args, "url", "");
          }
          const std::wstring wide_title = Utf8ToWide(title);
          const std::wstring wide_body = Utf8ToWide(body);
          bool blocked = false;
          if (ShowDeadlineToast(wide_title, wide_body, url, blocked)) {
            result->Success(flutter::EncodableValue(true));
          } else if (blocked || !ShowDeadlineNotification(
                                    hwnd, wide_title, wide_body, url, result)) {
            result->Success(flutter::EncodableValue(false));
          }
          return;
        }
        if (call.method_name() == "takePendingNotificationUrl") {
          flutter::EncodableValue pending_url;
          if (!pending_notification_url_.empty()) {
            pending_url = flutter::EncodableValue(pending_notification_url_);
            pending_notification_url_.clear();
          }
          pending_notification_url_taken_ = true;
          result->Success(pending_url);
          return;
        }
        result->NotImplemented();
      });
  notification_channel_ = std::move(notifications_channel);
  app_update_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "net.yoshida.morebettergakujo/windows_app_installer",
          &flutter::StandardMethodCodec::GetInstance());
  app_update_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<NotificationResult> reply) {
        if (call.method_name() != "install") {
          reply->NotImplemented();
          return;
        }
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (!args) {
          reply->Error("invalid_file");
          return;
        }
        if (app_update_reply_) {
          reply->Error("update_in_progress");
          return;
        }
        const auto path = Utf8ToWide(StringArg(*args, "path", ""));
        const auto sha256 = StringArg(*args, "sha256", "");
        const HWND hwnd = GetHandle();
        if (!SetTimer(hwnd, kAppUpdateTimer, 100, nullptr)) {
          reply->Error("launch_failed");
          return;
        }
        app_update_reply_ = std::move(reply);
        app_update_result_ = std::make_shared<std::atomic<AppUpdateResult>>(
            AppUpdateResult::pending);
        try {
          std::thread([hwnd, path, sha256, status = app_update_result_] {
            status->store(StartAppUpdate(hwnd, path, sha256));
          }).detach();
        } catch (const std::exception&) {
          app_update_result_->store(AppUpdateResult::failed);
        }
      });
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "net.yoshida.morebettergakujo/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [hwnd = GetHandle()](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() != "closeWindow") {
          result->NotImplemented();
          return;
        }
        if (!PostMessageW(hwnd, WM_CLOSE, 0, 0)) {
          result->Error("window_close_failed");
          return;
        }
        result->Success();
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  DeleteAllDeadlineNotifications(GetHandle());
  KillTimer(GetHandle(), kAppUpdateTimer);
  app_update_reply_.reset();
  app_update_result_.reset();
  app_update_channel_.reset();
  notification_channel_.reset();
  window_channel_.reset();
  if (flutter_controller_) {
    if (flutter_controller_->view()) {
      SetWindowSubclass(flutter_controller_->view()->GetNativeWindow(),
                        IgnoreAccessibilityRequests, 1, 0);
    }
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Send method replies on the Flutter platform thread.
  if (message == WM_TIMER && wparam == kAppUpdateTimer && app_update_result_) {
    const auto status = app_update_result_->load();
    if (status != AppUpdateResult::pending) {
      KillTimer(hwnd, kAppUpdateTimer);
      auto reply = std::move(app_update_reply_);
      app_update_result_.reset();
      if (status == AppUpdateResult::started ||
          status == AppUpdateResult::cancelled) {
        reply->Success(flutter::EncodableValue(status == AppUpdateResult::started));
      } else {
        reply->Error(status == AppUpdateResult::invalid_file ? "invalid_file"
                                                            : "launch_failed");
      }
    }
    return 0;
  }
  if (message == WM_COPYDATA) {
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (!data || data->dwData != kDeadlineNotificationCopyDataId ||
        !data->lpData || data->cbData == 0 || data->cbData > 32768) {
      return FALSE;
    }
    const std::string url(static_cast<const char*>(data->lpData), data->cbData);
    if (!ConfirmDeadlineNotificationUrl(url)) {
      return FALSE;
    }
    if (IsIconic(hwnd)) {
      ShowWindow(hwnd, SW_RESTORE);
    }
    SetForegroundWindow(hwnd);
    if (!pending_notification_url_taken_) {
      // A second launch can arrive before Dart takes the startup URL.
      pending_notification_url_ = url;
    } else if (notification_channel_) {
      notification_channel_->InvokeMethod(
          "deadlineNotificationTapped",
          std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
              {flutter::EncodableValue("url"), flutter::EncodableValue(url)}}));
    }
    return TRUE;
  }

  if (message == WM_TIMER &&
      pending_balloon_results.count(static_cast<UINT>(wparam)) != 0) {
    DeleteDeadlineNotification(hwnd, static_cast<UINT>(wparam));
    return 0;
  }

  if (message == kDeadlineNotificationCallbackMessage) {
    const UINT notification_id = static_cast<UINT>(wparam);
    const UINT callback_message = static_cast<UINT>(lparam);
    if (callback_message == NIN_BALLOONSHOW) {
      CompleteBalloonResult(hwnd, notification_id, true);
      return 0;
    }
    if (callback_message == NIN_BALLOONUSERCLICK) {
      CompleteBalloonResult(hwnd, notification_id, true);
      const auto url = deadline_notification_urls.find(notification_id);
      if (url != deadline_notification_urls.end()) {
        if (!ConfirmDeadlineNotificationUrl(url->second)) {
          DeleteDeadlineNotification(hwnd, notification_id);
          return 0;
        }
        if (IsIconic(hwnd)) {
          ShowWindow(hwnd, SW_RESTORE);
        }
        SetForegroundWindow(hwnd);
        if (notification_channel_) {
          notification_channel_->InvokeMethod(
              "deadlineNotificationTapped",
              std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
                  {flutter::EncodableValue("url"),
                   flutter::EncodableValue(url->second)}}));
        }
      }
      DeleteDeadlineNotification(hwnd, notification_id);
      return 0;
    }
    if (IsDeadlineNotificationDismissed(callback_message)) {
      DeleteDeadlineNotification(hwnd, notification_id);
      return 0;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
