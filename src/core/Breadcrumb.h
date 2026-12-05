#pragma once
// A tiny trail for hard-to-see start-up problems: when the environment variable KINOZ_BREADCRUMB names a file, the program
// appends a line there at a few fixed points (plain Win32, no Qt, so it works before the application object exists).
// Without the variable nothing happens. Used by the setup test to find where a process stands still.
#ifdef _WIN32
#include <windows.h>
#include <cstring>
inline void breadcrumb(const char* what) {
    wchar_t path[MAX_PATH];
    const DWORD n = GetEnvironmentVariableW(L"KINOZ_BREADCRUMB", path, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    HANDLE h = CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    char line[160];
    const int len = wsprintfA(line, "%lu ms  %s\r\n", GetTickCount(), what);
    DWORD written = 0;
    WriteFile(h, line, DWORD(len), &written, nullptr);
    CloseHandle(h);
}
#else
inline void breadcrumb(const char*) {}
#endif
