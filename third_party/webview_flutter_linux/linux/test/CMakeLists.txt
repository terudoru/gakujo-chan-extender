cmake_minimum_required(VERSION 3.10)
project(webview_all_linux_native_tests LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(WEBKIT REQUIRED IMPORTED_TARGET webkit2gtk-4.1)

add_executable(download_policy_test
  download_policy_test.cc
  ../src/webview/download_policy.cc
)
target_include_directories(download_policy_test PRIVATE ../src)
target_link_libraries(download_policy_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(download_policy_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)

enable_testing()
add_executable(preview_scheme_test preview_scheme_test.cc ../src/webview/preview_scheme.cc)
target_include_directories(preview_scheme_test PRIVATE ../src)
target_link_libraries(preview_scheme_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(preview_scheme_test PRIVATE -Wall -Wextra -Werror)
add_test(NAME preview_scheme COMMAND preview_scheme_test)
set_tests_properties(preview_scheme PROPERTIES SKIP_RETURN_CODE 77 TIMEOUT 45)
add_test(NAME download_policy COMMAND download_policy_test)
add_executable(message_bridge_test message_bridge_test.cc)
target_link_libraries(message_bridge_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(message_bridge_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME message_bridge COMMAND message_bridge_test)
add_executable(scroll_hook_test scroll_hook_test.cc)
target_link_libraries(scroll_hook_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(scroll_hook_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME scroll_hook COMMAND scroll_hook_test)
add_executable(history_navigation_test history_navigation_test.cc)

target_link_libraries(history_navigation_test PRIVATE PkgConfig::WEBKIT)

target_compile_options(history_navigation_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME history_navigation COMMAND history_navigation_test)
add_executable(native_dialog_keys_test native_dialog_keys_test.cc)
target_link_libraries(native_dialog_keys_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(native_dialog_keys_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME native_dialog_keys COMMAND native_dialog_keys_test)
add_executable(context_menu_test context_menu_test.cc)

target_link_libraries(context_menu_test PRIVATE PkgConfig::WEBKIT)

target_compile_options(context_menu_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME context_menu COMMAND context_menu_test)
add_executable(wheel_scroll_test wheel_scroll_test.cc)
target_link_libraries(wheel_scroll_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(wheel_scroll_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME wheel_scroll COMMAND wheel_scroll_test)
add_executable(pinch_zoom_test pinch_zoom_test.cc)

target_link_libraries(pinch_zoom_test PRIVATE PkgConfig::WEBKIT)

target_compile_options(pinch_zoom_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME pinch_zoom COMMAND pinch_zoom_test)
add_executable(pinch_zoom_dispatch_test pinch_zoom_dispatch_test.cc)

target_link_libraries(pinch_zoom_dispatch_test PRIVATE PkgConfig::WEBKIT)

target_compile_options(pinch_zoom_dispatch_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME pinch_zoom_dispatch COMMAND pinch_zoom_dispatch_test)
add_executable(environment_test
  environment_test.cc
  ../src/webview/webview_environment.cc
)
target_include_directories(environment_test PRIVATE ../src)
target_link_libraries(environment_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(environment_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME environment COMMAND environment_test)
foreach(test_name navigation_policy load_errors
                  permission_dialog file_chooser_dialog notification_activation
                  find download_staging print_dialog upload_picker)
  add_executable(${test_name}_test ${test_name}_test.cc)
  target_link_libraries(${test_name}_test PRIVATE PkgConfig::WEBKIT)
  target_compile_options(${test_name}_test PRIVATE -Wall -Wextra -Werror
    -Wno-unused-parameter)
  add_test(NAME ${test_name} COMMAND ${test_name}_test)
endforeach()
pkg_check_modules(GTKPRINT REQUIRED IMPORTED_TARGET gtk+-unix-print-3.0)
target_link_libraries(print_dialog_test PRIVATE PkgConfig::GTKPRINT)
set_tests_properties(print_dialog upload_picker PROPERTIES SKIP_RETURN_CODE 77 TIMEOUT 30)
add_executable(snapshot_test
  snapshot_test.cc
  ../src/webview/webview_snapshot.cc
)
target_include_directories(snapshot_test PRIVATE ../src)
target_link_libraries(snapshot_test PRIVATE PkgConfig::WEBKIT)
target_compile_options(snapshot_test PRIVATE -Wall -Wextra -Werror
  -Wno-unused-parameter)
add_test(NAME snapshot COMMAND snapshot_test)
# Download policy tests do not use the desktop accessibility service.
set_tests_properties(download_policy message_bridge scroll_hook
  history_navigation native_dialog_keys context_menu wheel_scroll pinch_zoom
  pinch_zoom_dispatch environment navigation_policy load_errors snapshot
  permission_dialog file_chooser_dialog notification_activation find
  download_staging
  PROPERTIES
  TIMEOUT 60
  ENVIRONMENT "NO_AT_BRIDGE=1"
)
