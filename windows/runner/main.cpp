#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>
#include <string>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  auto set_current_directory_to_executable = []() {
    wchar_t path[MAX_PATH];
    const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (length == 0 || length == MAX_PATH) {
      return;
    }
    std::wstring full_path(path, length);
    const size_t last_slash = full_path.find_last_of(L"\\/");
    if (last_slash == std::wstring::npos) {
      return;
    }
    const std::wstring exe_dir = full_path.substr(0, last_slash);
    ::SetCurrentDirectoryW(exe_dir.c_str());
  };

  set_current_directory_to_executable();

  std::vector<std::string> command_line_arguments;
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv != nullptr) {
    for (int i = 1; i < argc; i++) {
      command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
    }
    ::LocalFree(argv);
  }

  auto has_cli_flag = [&command_line_arguments]() {
    for (const auto& arg : command_line_arguments) {
      if (arg == "-e" || arg == "--export" || arg == "-export") {
        return true;
      }
    }
    return false;
  };

  const bool cliMode = has_cli_flag();
  bool mcpMode = false;
  bool previewMode = false;
  for (const auto& arg : command_line_arguments) {
    if (arg == "--mcp") {
      mcpMode = true;
      break;
    }
    if (arg == "--preview") {
      previewMode = true;
    }
  }

  if (mcpMode) {
    // MCP stdio: duplicate the inherited pipe handles before silencing CRT
    // printf (freopen_s closes the original stdout handle). Dart's Win32 FFI
    // reads/writes these duplicates directly, so stdout carries only JSON-RPC.
    HANDLE current_process = ::GetCurrentProcess();
    auto dup_std = [current_process](DWORD std_id) -> HANDLE {
      HANDLE source = ::GetStdHandle(std_id);
      HANDLE copy = nullptr;
      if (source == nullptr || source == INVALID_HANDLE_VALUE) return nullptr;
      ::DuplicateHandle(current_process, source, current_process, &copy,
                        0, TRUE, DUPLICATE_SAME_ACCESS);
      return copy;
    };
    HANDLE mcp_in = dup_std(STD_INPUT_HANDLE);
    HANDLE mcp_out = dup_std(STD_OUTPUT_HANDLE);
    HANDLE mcp_err = dup_std(STD_ERROR_HANDLE);
    FILE* unused = nullptr;
    freopen_s(&unused, "NUL", "w", stdout);
    if (mcp_out != nullptr) ::SetStdHandle(STD_OUTPUT_HANDLE, mcp_out);
    command_line_arguments.push_back(
        "--mcp-handles=" +
        std::to_string(reinterpret_cast<uintptr_t>(mcp_in)) + "," +
        std::to_string(reinterpret_cast<uintptr_t>(mcp_out)) + "," +
        std::to_string(reinterpret_cast<uintptr_t>(mcp_err)));
  } else if (cliMode) {
    // CLI: force attach/create console and redirect output
    bool consoleAttached = AttachToParentConsole();
    if (!consoleAttached) {
      CreateAndAttachConsole();
      consoleAttached = true;
    }
    if (consoleAttached) {
      printf("Yuzhan Trace Windows runner detected CLI flags, launching in console mode...\n");
      fflush(stdout);
    }

    // Handle console signals for CLI (Ctrl+C/close)
    SetConsoleCtrlHandler(
        [](DWORD ctrlType) -> BOOL {
          switch (ctrlType) {
            case CTRL_C_EVENT:
            case CTRL_BREAK_EVENT:
            case CTRL_CLOSE_EVENT:
            case CTRL_LOGOFF_EVENT:
            case CTRL_SHUTDOWN_EVENT:
              PostQuitMessage(0);
              return TRUE;
            default:
              return FALSE;
          }
        },
        TRUE);
  } else {
    // Non-CLI: keep default behavior, create console when debugging
    if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
      CreateAndAttachConsole();
    }
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, mcpMode);
  Win32Window::Point origin(previewMode ? 60 : 10, previewMode ? 40 : 10);
  Win32Window::Size size(previewMode ? 1080 : 1280, previewMode ? 760 : 720);
  // UTF-16 escapes keep the title correct regardless of source code page
  const wchar_t* window_title =
      previewMode ? L"\u8BED\u6808\u00B7Trace \u9884\u89C8"
                  : L"\u8BED\u6808\u00B7Trace";
  if (!window.Create(window_title, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
