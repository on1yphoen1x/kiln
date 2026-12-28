/*
 * Stands in for Steam's steamwebhelper.exe. Under Wine's macOS driver the
 * Chromium UI only draws when its GPU work runs inside the browser process, so
 * the main helper is started with extra flags. Child processes (they carry
 * --type=...) pass through untouched. KILN_WEBHELPER_FLAGS overrides the flags.
 */
#include <windows.h>
#include <wchar.h>

#define DEFAULT_FLAGS L"--in-process-gpu --disable-gpu"
#define REAL_NAME L"steamwebhelper_real.exe"

static const WCHAR *skip_program_name(const WCHAR *cmd)
{
    if (*cmd == L'"') {
        cmd++;
        while (*cmd && *cmd != L'"') cmd++;
        if (*cmd) cmd++;
    } else {
        while (*cmd && *cmd != L' ' && *cmd != L'\t') cmd++;
    }
    while (*cmd == L' ' || *cmd == L'\t') cmd++;
    return cmd;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, LPWSTR unused, int show)
{
    WCHAR real[MAX_PATH];
    WCHAR override[1024];
    const WCHAR *args;
    const WCHAR *flags = L"";
    WCHAR *slash;
    WCHAR *cmdline;
    size_t length;
    DWORD n;
    DWORD code = 1;
    STARTUPINFOW startup;
    PROCESS_INFORMATION child;
    HANDLE job;
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits;

    (void)instance; (void)previous; (void)unused; (void)show;

    n = GetModuleFileNameW(NULL, real, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 1;
    slash = wcsrchr(real, L'\\');
    if (!slash || (size_t)(slash - real) + 1 + wcslen(REAL_NAME) >= MAX_PATH) return 1;
    wcscpy(slash + 1, REAL_NAME);

    args = skip_program_name(GetCommandLineW());
    if (!wcsstr(args, L"--type=")) {
        n = GetEnvironmentVariableW(L"KILN_WEBHELPER_FLAGS", override, 1024);
        flags = (n > 0 && n < 1024) ? override : DEFAULT_FLAGS;
    }

    length = wcslen(real) + wcslen(args) + wcslen(flags) + 8;
    cmdline = HeapAlloc(GetProcessHeap(), 0, length * sizeof(WCHAR));
    if (!cmdline) return 1;
    _snwprintf(cmdline, length, L"\"%ls\" %ls%ls%ls", real, args, *flags ? L" " : L"", flags);
    cmdline[length - 1] = 0;

    /* Steam kills this process when it wants the helper gone; the job takes
     * the real helper down with it. */
    job = CreateJobObjectW(NULL, NULL);
    if (job) {
        ZeroMemory(&limits, sizeof(limits));
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits));
    }

    ZeroMemory(&startup, sizeof(startup));
    startup.cb = sizeof(startup);
    GetStartupInfoW(&startup);
    if (!CreateProcessW(real, cmdline, NULL, NULL, TRUE, CREATE_SUSPENDED, NULL, NULL, &startup, &child))
        return 1;
    if (job) AssignProcessToJobObject(job, child.hProcess);
    ResumeThread(child.hThread);
    CloseHandle(child.hThread);

    WaitForSingleObject(child.hProcess, INFINITE);
    GetExitCodeProcess(child.hProcess, &code);
    CloseHandle(child.hProcess);
    return (int)code;
}
