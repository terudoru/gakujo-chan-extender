#ifndef RUNNER_APP_UPDATE_H_
#define RUNNER_APP_UPDATE_H_

#include <windows.h>

#include <string>

enum class AppUpdateResult { pending, started, cancelled, invalid_file, failed };

// Runs off the Flutter platform thread. The installer signals once its
// elevated instance is ready for the application to close.
AppUpdateResult StartAppUpdate(HWND owner, const std::wstring& path,
                               const std::string& sha256);

#endif  // RUNNER_APP_UPDATE_H_
