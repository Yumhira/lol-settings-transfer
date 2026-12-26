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
} finally {
    Get-Process | Where-Object MainWindowTitle -eq 'LoL - Settings Transfer' | Stop-Process -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $client.Id -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath "$lol\lockfile" -ErrorAction SilentlyContinue
}
