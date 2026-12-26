// Lance le script rangé dans les ressources de ce fichier avec le PowerShell de Windows, sans fenêtre noire.
#include <windows.h>
#include <wchar.h>

static int fail(void) {
    MessageBoxW(NULL, L"PowerShell could not be started.\n\nThe tool needs it to work.", L"LoL - Settings Transfer", MB_ICONERROR);
    return 1;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR args, int show) {
    wchar_t self[4096], system[MAX_PATH], shell[MAX_PATH + 64], command[1024];
    DWORD n = GetModuleFileNameW(NULL, self, 4096);
    if (!n || n >= 4096 || !GetSystemDirectoryW(system, MAX_PATH)) return fail();
    SetEnvironmentVariableW(L"SELF", self);
    // Chemin complet : on ne lance pas un autre powershell.exe trouvé dans le PATH.
    swprintf(shell, MAX_PATH + 64, L"%ls\\WindowsPowerShell\\v1.0\\powershell.exe", system);
    swprintf(command, 1024, L"\"%ls\" -NoProfile -STA -Command \"$t = [IO.File]::ReadAllText($env:SELF, [Text.Encoding]::UTF8); "
        L"$a = $t.LastIndexOf('#LOL-SCRIPT#', [StringComparison]::Ordinal); "
        L". ([scriptblock]::Create($t.Substring($a, $t.LastIndexOf('#LOL-END#', [StringComparison]::Ordinal) - $a)))\"", shell);
    // Un identifiant propre à l'outil : sans lui, la barre des tâches montre l'icône de PowerShell.
    wchar_t id[] = L"Yumhira.LoLSettingsTransfer";
    STARTUPINFOW start = { .cb = sizeof start, .lpTitle = id, .dwFlags = STARTF_FORCEONFEEDBACK | STARTF_TITLEISAPPID };
    PROCESS_INFORMATION process;
    if (!CreateProcessW(shell, command, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &start, &process)) return fail();
    CloseHandle(process.hThread); CloseHandle(process.hProcess);
    return 0;
}
