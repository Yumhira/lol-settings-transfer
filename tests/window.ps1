# Opens the built .exe on a real Windows, walks through a transfer, and takes screenshots.
#   powershell -File tests\window.ps1 [folder for the screenshots]
# Refuses to run if the LoL client is installed: the fake client would replace its lockfile.
# ASCII only: Windows PowerShell 5.1 reads scripts without a BOM as ANSI.
param([string]$Shots = 'shots')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$lol = 'C:\Riot Games\League of Legends'
if (Test-Path (Join-Path $lol 'LeagueClient.exe')) { throw 'LoL is installed here: run this test on another machine.' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$null = New-Item -ItemType Directory -Force $Shots
$Shots = (Resolve-Path $Shots).Path
$work = Join-Path ([IO.Path]::GetTempPath()) "lst-window-$PID"
$null = New-Item -ItemType Directory -Force $work
function Set-Client($Control) { [IO.File]::WriteAllText("$work\control.json", (ConvertTo-Json $Control -Compress)) }
function Save-Shot($Name) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = New-Object Drawing.Bitmap $area.Width, $area.Height
    [Drawing.Graphics]::FromImage($image).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $image.Save("$Shots\$Name.png")
}
# Waits for a control by its text, then returns it.
function Find-Text($Text, $Seconds = 30) {
    $named = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty), $Text
    for ($i = 0; $i -lt $Seconds * 4; $i++) {
        $found = $script:window.FindFirst('Descendants', $named)
        if ($found -and -not $found.Current.IsOffscreen) { return $found }
        Start-Sleep -Milliseconds 250
    }
    Save-Shot 'failed'
    throw "Not found in the window: $Text"
}
function Press($Text) { (Find-Text $Text).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }

Set-Client @{ account = $null }
$client = Start-Process python -ArgumentList "`"$repo\tests\fake_client.py`"", "`"$work`"", "`"$lol`"" -PassThru -WindowStyle Hidden
try {
    $null = Start-Process (Join-Path $repo 'dist\LoL - Settings Transfer.exe')
    $title = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty), 'LoL - Settings Transfer'
    for ($i = 0; $i -lt 240 -and -not $window; $i++) { $script:window = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $title); Start-Sleep -Milliseconds 250 }
    if (-not $window) { Save-Shot 'failed'; throw 'The window did not open.' }
    $null = Find-Text 'Open LoL and log in'; Save-Shot '0-waiting'
    Set-Client @{ account = 'A' }
    $null = Find-Text 'Yes, copy its settings'; Start-Sleep 1; Save-Shot '1-account-a'
    Press 'Yes, copy its settings'
    $null = Find-Text 'Log in to your other account'; Start-Sleep 1; Save-Shot '2-account-b'
    Set-Client @{ account = 'B'; slots = 9 }
    $null = Find-Text 'Copy everything'; Start-Sleep 1; Save-Shot '3-choice'
    Press 'Copy everything'
    $null = Find-Text 'Everything is in place' 60; Start-Sleep 1; Save-Shot '4-report'
    Press 'Undo the transfer'
    $null = Find-Text 'Transfer undone' 60; Start-Sleep 1; Save-Shot '5-undone'
    if (-not ([IO.File]::ReadAllText("$work\state.json") | ConvertFrom-Json).intactB) { throw 'Account B is not back to its first state.' }
    'The window works: copy, transfer, report and undo.'

    # An old version updates itself to the built one. Its download step reads local files instead of GitHub.
    # Same length everywhere: the script sits in the resources of the .exe.
    $window.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close()
    Set-Client @{ account = $null }
    $latin = [Text.Encoding]::GetEncoding(28591)
    $code = $latin.GetString([IO.File]::ReadAllBytes((Join-Path $repo 'dist\LoL - Settings Transfer.exe')))
    $version = [regex]::Match($code, "appVersion = '([\d.]+)'").Groups[1].Value
    $line = [regex]::Match($code, '& curl\.exe -sfL [^\r]+').Value
    $fake = 'Copy-Item "$env:LST_WEB\$OutFile" $OutFile'
    $old = Join-Path $work 'Old tool.exe'
    [IO.File]::WriteAllBytes($old, $latin.GetBytes($code.Replace("appVersion = '$version'", "appVersion = '$('0' + $version.Substring(1))'").Replace($line, $fake.PadRight($line.Length))))
    $env:LST_WEB = Join-Path $work 'web'
    $null = New-Item -ItemType Directory $env:LST_WEB
    Copy-Item (Join-Path $repo 'dist\LoL - Settings Transfer.exe') "$env:LST_WEB\lol-transfert-maj.exe"
    $hash = (Get-FileHash "$env:LST_WEB\lol-transfert-maj.exe" -Algorithm SHA256).Hash.ToLower()
    [IO.File]::WriteAllText("$env:LST_WEB\lol-transfert-maj.json", (ConvertTo-Json @{ tag_name = "v$version"; assets = @(@{ name = 'tool.exe'; digest = "sha256:$hash"; browser_download_url = "https://github.com/Yumhira/lol-settings-transfer/releases/download/v$version/tool.exe" }) } -Depth 5))
    function Wait-Window { $script:window = $null; for ($i = 0; $i -lt 240 -and -not $script:window; $i++) { Start-Sleep -Milliseconds 250; $script:window = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $title) }; if (-not $script:window) { Save-Shot 'failed'; throw 'The window did not open.' } }
    Start-Sleep 3
    $null = Start-Process $old
    Wait-Window
    $null = Find-Text "Version $version is available"; Start-Sleep 1; Save-Shot '6-update'
    $before = $window.Current.ProcessId
    Press 'Update'
    for ($i = 0; $i -lt 240 -and (Get-Process -Id $before -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 250 }
    Wait-Window
    $null = Find-Text "v$version by Yumhira"; Start-Sleep 1; Save-Shot '7-updated'
    if ((Get-FileHash $old).Hash -ne (Get-FileHash (Join-Path $repo 'dist\LoL - Settings Transfer.exe')).Hash) { throw 'The file was not replaced.' }
    'The update works: found, downloaded, replaced and reopened.'
} finally {
    Get-Process | Where-Object MainWindowTitle -eq 'LoL - Settings Transfer' | Stop-Process -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $client.Id -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath "$lol\lockfile" -ErrorAction SilentlyContinue
}
