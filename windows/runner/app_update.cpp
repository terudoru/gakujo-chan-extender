#include "app_update.h"

#include <bcrypt.h>
#include <sddl.h>
#include <shellapi.h>

#include <array>
#include <memory>
#include <vector>

namespace {

using Handle = std::unique_ptr<void, decltype(&CloseHandle)>;

Handle OpenUpdatePath(const std::wstring& path, bool directory,
                      bool follow_reparse_point = false) {
  DWORD flags = directory ? FILE_FLAG_BACKUP_SEMANTICS : 0;
  if (!follow_reparse_point) {
    flags |= FILE_FLAG_OPEN_REPARSE_POINT;
  }
  HANDLE raw =
      CreateFileW(path.c_str(), directory ? FILE_READ_ATTRIBUTES : GENERIC_READ,
                  FILE_SHARE_READ, nullptr, OPEN_EXISTING, flags, nullptr);
  Handle handle(raw == INVALID_HANDLE_VALUE ? nullptr : raw, CloseHandle);
  BY_HANDLE_FILE_INFORMATION info = {};
  if (handle &&
      (!GetFileInformationByHandle(handle.get(), &info) ||
       (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
       ((info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) != directory)) {
    handle.reset();
  }
  return handle;
}

std::wstring FinalPath(HANDLE handle) {
  std::wstring path(32768, L'\0');
  const DWORD size = GetFinalPathNameByHandleW(
      handle, path.data(), static_cast<DWORD>(path.size()), VOLUME_NAME_DOS);
  if (size < 7 || size >= path.size() || path.compare(0, 4, L"\\\\?\\") != 0 ||
      path[5] != L':' || path[6] != L'\\') {
    return {};
  }
  return path.substr(4, size - 4);
}

bool SamePath(const std::wstring& left, const std::wstring& right) {
  return CompareStringOrdinal(left.c_str(), -1, right.c_str(), -1, TRUE) ==
         CSTR_EQUAL;
}

template <typename Char, size_t Size>
std::basic_string<Char> Hex(const std::array<UCHAR, Size>& bytes) {
  constexpr char digits[] = "0123456789abcdef";
  std::basic_string<Char> hex;
  hex.reserve(Size * 2);
  for (const auto byte : bytes) {
    hex.push_back(static_cast<Char>(digits[byte >> 4]));
    hex.push_back(static_cast<Char>(digits[byte & 15]));
  }
  return hex;
}

bool VerifyDigest(HANDLE file, const std::string& expected) {
  BCRYPT_ALG_HANDLE raw_algorithm = nullptr;
  if (BCryptOpenAlgorithmProvider(&raw_algorithm, BCRYPT_SHA256_ALGORITHM,
                                  nullptr, 0) < 0) {
    return false;
  }
  const auto close_algorithm = [](void* handle) {
    BCryptCloseAlgorithmProvider(handle, 0);
  };
  const std::unique_ptr<void, decltype(close_algorithm)> algorithm(
      raw_algorithm, close_algorithm);
  ULONG object_size = 0;
  ULONG written = 0;
  if (BCryptGetProperty(algorithm.get(), BCRYPT_OBJECT_LENGTH,
                        reinterpret_cast<PUCHAR>(&object_size),
                        sizeof(object_size), &written, 0) < 0) {
    return false;
  }
  std::vector<UCHAR> object(object_size);
  BCRYPT_HASH_HANDLE raw_hash = nullptr;
  if (BCryptCreateHash(algorithm.get(), &raw_hash, object.data(), object_size,
                       nullptr, 0, 0) < 0) {
    return false;
  }
  const std::unique_ptr<void, decltype(&BCryptDestroyHash)> hash(
      raw_hash, BCryptDestroyHash);
  std::array<UCHAR, 64 * 1024> buffer;
  for (;;) {
    DWORD count = 0;
    if (!ReadFile(file, buffer.data(), static_cast<DWORD>(buffer.size()), &count,
                  nullptr)) {
      return false;
    }
    if (count == 0) {
      break;
    }
    if (BCryptHashData(hash.get(), buffer.data(), count, 0) < 0) {
      return false;
    }
  }
  std::array<UCHAR, 32> digest = {};
  return BCryptFinishHash(hash.get(), digest.data(),
                          static_cast<ULONG>(digest.size()), 0) >= 0 &&
         Hex<char>(digest) == expected;
}

std::wstring GetInstallDirectory() {
  HANDLE raw_token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &raw_token)) {
    return {};
  }
  const Handle token(raw_token, CloseHandle);
  TOKEN_ELEVATION elevation = {};
  DWORD size = 0;
  if (!GetTokenInformation(token.get(), TokenElevation, &elevation,
                           sizeof(elevation), &size) ||
      elevation.TokenIsElevated) {
    return {};
  }
  std::wstring exe(32768, L'\0');
  const DWORD length = GetModuleFileNameW(
      nullptr, exe.data(), static_cast<DWORD>(exe.size()));
  if (!length || length >= exe.size()) {
    return {};
  }
  exe.resize(length);
  const auto separator = exe.find_last_of(L'\\');
  if (separator == std::wstring::npos) {
    return {};
  }
  const auto directory = exe.substr(0, separator + 1);
  const DWORD attributes =
      GetFileAttributesW((directory + L"unins000.exe").c_str());
  return attributes != INVALID_FILE_ATTRIBUTES &&
                 (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0
             ? directory
             : std::wstring();
}

Handle CreateSetupEvent(const std::wstring& name) {
  // Setup may use a different administrator account at the UAC prompt.
  // The owner can wait, but only the elevated Setup can signal the event.
  PSECURITY_DESCRIPTOR raw_descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          L"D:(A;;0x00100000;;;OW)(A;;0x0002;;;BA)(A;;GA;;;SY)", SDDL_REVISION_1,
          &raw_descriptor, nullptr)) {
    return Handle(nullptr, CloseHandle);
  }
  const std::unique_ptr<void, decltype(&LocalFree)> descriptor(raw_descriptor,
                                                              LocalFree);
  SECURITY_ATTRIBUTES attributes = {sizeof(SECURITY_ATTRIBUTES),
                                    descriptor.get(), FALSE};
  HANDLE raw_event = CreateEventExW(&attributes, name.c_str(),
                                    CREATE_EVENT_MANUAL_RESET, SYNCHRONIZE);
  const DWORD error = GetLastError();
  Handle event(raw_event, CloseHandle);
  if (error == ERROR_ALREADY_EXISTS) {
    event.reset();
  }
  return event;
}

}  // namespace

AppUpdateResult StartAppUpdate(HWND owner, const std::wstring& path,
                               const std::string& sha256) {
  const auto install_directory = GetInstallDirectory();
  if (install_directory.empty()) {
    return AppUpdateResult::failed;
  }
  // Match path_provider_windows and the shared download directory exactly.
  std::wstring temp(32768, L'\0');
  const DWORD length = GetTempPathW(static_cast<DWORD>(temp.size()), temp.data());
  if (!length || length >= temp.size()) {
    return AppUpdateResult::failed;
  }
  temp.resize(length);
  if (path.find(L'\0') != std::wstring::npos ||
      !SamePath(path, temp + L"app_update\\update.exe")) {
    return AppUpdateResult::invalid_file;
  }

  if (temp.size() > 3 && temp.back() == L'\\') {
    temp.pop_back();
  }
  // Pin the real temp directory, even when TEMP itself points through a junction.
  const auto temp_handle = OpenUpdatePath(temp, true, true);
  if (!temp_handle) {
    return AppUpdateResult::invalid_file;
  }
  auto final_temp = FinalPath(temp_handle.get());
  if (final_temp.empty()) {
    return AppUpdateResult::invalid_file;
  }
  if (final_temp.back() != L'\\') {
    final_temp += L'\\';
  }
  const auto update_directory = final_temp + L"app_update";
  const auto expected_path = update_directory + L"\\update.exe";
  const auto directory = OpenUpdatePath(update_directory, true);
  const auto file = OpenUpdatePath(expected_path, false);
  if (!directory || !file) {
    return AppUpdateResult::invalid_file;
  }
  const auto final_path = FinalPath(file.get());
  if (!SamePath(FinalPath(directory.get()), update_directory) ||
      !SamePath(final_path, expected_path) ||
      !VerifyDigest(file.get(), sha256)) {
    return AppUpdateResult::invalid_file;
  }

  std::array<UCHAR, 16> nonce = {};
  if (BCryptGenRandom(nullptr, nonce.data(), static_cast<ULONG>(nonce.size()),
                      BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0) {
    return AppUpdateResult::failed;
  }
  const auto event_name = L"Local\\Yoshida.MoreBetterGakujo.Update." +
                          Hex<wchar_t>(nonce);
  const auto event = CreateSetupEvent(event_name);
  if (!event) {
    return AppUpdateResult::failed;
  }

  const HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED |
                                                 COINIT_DISABLE_OLE1DDE);
  if (FAILED(com)) {
    return AppUpdateResult::failed;
  }
  // Inno's asInvoker loader must start unelevated so it can retain the
  // original user's credentials when it elevates Setup itself.
  // Double the trailing backslash before the closing argument quote.
  const std::wstring args =
      L"/SILENT /SP- /NOCANCEL /NORESTART /NORESTARTAPPLICATIONS "
      L"/MBGUPDATE=" + event_name + L" /DIR=\"" + install_directory + L"\\\"";
  SHELLEXECUTEINFOW launch = {};
  launch.cbSize = sizeof(launch);
  launch.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
  launch.hwnd = owner;
  launch.lpVerb = L"open";
  launch.lpFile = final_path.c_str();
  launch.lpParameters = args.c_str();
  launch.nShow = SW_SHOWNORMAL;
  const BOOL opened = ShellExecuteExW(&launch);
  const DWORD error = opened ? ERROR_SUCCESS : GetLastError();
  CoUninitialize();
  const Handle process(launch.hProcess, CloseHandle);
  if (!opened || !process) {
    return error == ERROR_CANCELLED ? AppUpdateResult::cancelled
                                    : AppUpdateResult::failed;
  }

  // Stay locked through Inno's second, elevated open of the installer.
  const HANDLE signals[] = {event.get(), process.get()};
  const DWORD signalled = WaitForMultipleObjects(2, signals, FALSE, INFINITE);
  if (signalled == WAIT_OBJECT_0) {
    return AppUpdateResult::started;
  }
  DWORD exit_code = 0;
  if (signalled == WAIT_OBJECT_0 + 1 &&
      GetExitCodeProcess(process.get(), &exit_code) && exit_code == 2) {
    return AppUpdateResult::cancelled;
  }
  return AppUpdateResult::failed;
}
