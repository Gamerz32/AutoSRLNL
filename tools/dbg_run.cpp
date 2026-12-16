// dbg_run.cpp — Launches a target process under a minimal Win32 debug loop
// and prints all OutputDebugStringA/W messages and DLL load events for AutoSR DLLs.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdio>
#include <string>
#include <vector>

int wmain(int argc, wchar_t** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "Usage: %s <cmdline...>\n", "dbg_run.exe");
        return 1;
    }
    std::wstring cmdline;
    for (int i = 1; i < argc; ++i) {
        if (i > 1) cmdline += L" ";
        cmdline += argv[i];
    }

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(nullptr, cmdline.data(), nullptr, nullptr, TRUE,
                        DEBUG_ONLY_THIS_PROCESS, nullptr, nullptr, &si, &pi)) {
        std::printf("[dbg_run] CreateProcessW failed: %lu\n", GetLastError());
        return 1;
    }

    DEBUG_EVENT ev{};
    while (WaitForDebugEvent(&ev, INFINITE)) {
        DWORD cont = DBG_CONTINUE;
        if (ev.dwDebugEventCode == OUTPUT_DEBUG_STRING_EVENT) {
            auto& ods = ev.u.DebugString;
            if (ods.fUnicode) {
                std::vector<wchar_t> buf(ods.nDebugStringLength + 1, 0);
                SIZE_T read = 0;
                ReadProcessMemory(pi.hProcess, ods.lpDebugStringData, buf.data(),
                                  ods.nDebugStringLength * sizeof(wchar_t), &read);
                std::wprintf(L"[ODS] %ls", buf.data());
            } else {
                std::vector<char> buf(ods.nDebugStringLength + 1, 0);
                SIZE_T read = 0;
                ReadProcessMemory(pi.hProcess, ods.lpDebugStringData, buf.data(),
                                  ods.nDebugStringLength, &read);
                std::printf("[ODS] %s", buf.data());
            }
            std::fflush(stdout);
        } else if (ev.dwDebugEventCode == EXCEPTION_DEBUG_EVENT) {
            if (ev.u.Exception.ExceptionRecord.ExceptionCode != EXCEPTION_BREAKPOINT) {
                if (!ev.u.Exception.dwFirstChance) {
                    std::printf("[EXC] code=0x%08lX at %p (addr=%p)\n",
                                ev.u.Exception.ExceptionRecord.ExceptionCode,
                                ev.u.Exception.ExceptionRecord.ExceptionAddress,
                                (void*)ev.u.Exception.ExceptionRecord.ExceptionInformation[1]);
                }
                cont = DBG_EXCEPTION_NOT_HANDLED;
            }
        } else if (ev.dwDebugEventCode == EXIT_PROCESS_DEBUG_EVENT) {
            std::printf("[dbg_run] Child exited with code 0x%08lX\n", ev.u.ExitProcess.dwExitCode);
            ContinueDebugEvent(ev.dwProcessId, ev.dwThreadId, cont);
            break;
        }
        ContinueDebugEvent(ev.dwProcessId, ev.dwThreadId, cont);
    }

    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return 0;
}
