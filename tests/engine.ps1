# Tests the transfer engine, without the window, against the fake client.
#   python3 build.py ; pwsh tests/engine.ps1          (Linux, macOS)
#   python build.py ; powershell -File tests\engine.ps1   (Windows PowerShell 5.1)
# ASCII only: Windows PowerShell 5.1 reads scripts without a BOM as ANSI.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([IO.Path]::GetTempPath()) "lst-test-$PID"
$null = New-Item -ItemType Directory -Force $work
$env:SELF = Join-Path $work 'tool.cmd'
$python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { Set-Alias curl.exe (Get-Command curl -CommandType Application | Select-Object -First 1).Source }

$script:failed = 0
function Check($Name, $Ok) { if ($Ok) { "ok      $Name" } else { "FAILED  $Name"; $script:failed++ } }
function Set-Client($Control) { [IO.File]::WriteAllText("$work/control.json", (ConvertTo-Json $Control -Compress)) }
function Get-State { [IO.File]::ReadAllText("$work/state.json") | ConvertFrom-Json }

# Everything in the built tool except the window.
$code = [IO.File]::ReadAllText((Join-Path $repo 'dist/LoL - Settings Transfer.cmd')).Replace("`r`n", "`n")
$from = $code.IndexOf('$engine = {') + 11; $worker = $code.IndexOf('$worker = {')
. ([scriptblock]::Create($code.Substring($from, $code.LastIndexOf('}', $worker) - $from)))
$from = $code.IndexOf('$languages = ['); $to = $code.IndexOf('$xaml = @')
. ([scriptblock]::Create($code.Substring($from, $to - $from)))
$backupRoot = "$work/saves"
function Get-Lockfile { "$work/lockfile" }

$client = Start-Process $python -ArgumentList "`"$repo/tests/fake_client.py`"", "`"$work`"" -PassThru
try {
    for ($i = 0; $i -lt 60 -and -not (Test-Path "$work/lockfile"); $i++) { Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 500

    Set-Client @{ account = 'A' }
    $source = Save-Settings (Get-Me) 'source' $null
    Set-Client @{ account = 'B'; slots = 9 }
    $b = Get-Me
    $all = @{ Dir = $source; From = 'A'; Me = $b; Cats = $categories }
    $undo = { param($Report) Get-Verdict (Set-Settings @{ Undo = $true; Dir = $Report.BackupDir; From = 'save'; Me = $b; Cats = $Report.Cats; DropRunes = $Report.NewRunes; DropSets = $Report.NewSets }) }

    $r = Get-Verdict (Set-Settings $all); $s = Get-State
    Check 'full transfer: everything is in place' ($r.Kind -eq 'ok' -and (Get-Total $r 'Ok') -eq (Get-Total $r 'Total'))
    Check 'full transfer: hotkeys follow, key above Tab included' ($s.keysB.evtCastSpell1 -like '`[a`]*' -and $s.keysB.evtChampionOnly -eq '[`]')
    Start-Sleep -Milliseconds 800; $s = Get-State
    Check 'full transfer: the voice keys follow, although the voice chat keeps its own copy' (($s.keysB.evtPushToTalkTeam, $s.keysB.evtPushToTalk) -notmatch '\[[0c]\]').Count
    Check 'full transfer: the voice chat does not take the key of another hotkey' ($s.keysB.evtShowCharacterMenu -eq '[c]')
    Check 'full transfer: runes and item sets are added, the old ones stay' ($s.runesB.Count -eq 5 -and $s.setsB.Count -eq 3)
    Check 'full transfer: account A is untouched' $s.intactA
    $u = & $undo $r
    Check 'undo: account B is back to its first state' ($u.Kind -eq 'ok' -and (Get-State).intactB)

    $r = Get-Verdict (Set-Settings ($all + @{} | ForEach-Object { $_.Cats = @('mouse'); $_ })); $s = Get-State
    Check 'one category only: hotkeys do not move' ($r.Kind -eq 'ok' -and $s.keysB.evtCastSpell1 -like '`[q`]*')
    $null = & $undo $r
    $all.Cats = $categories

    Set-Client @{ account = 'B'; slots = 9; ignore = @('MinimapScale') }
    $r = Get-Verdict (Set-Settings $all)
    Check 'ignored setting: reported, and only it' ($r.Kind -eq 'incomplete' -and @($r.Bad).Count -eq 1 -and $r.CanUndo)
    foreach ($lang in @($languages.Keys)) {
        $text = Format-Report $r
        Check "report in $lang" ($text -notmatch "[\x1e\x1f]|\{\d\}|\b(sum|rep|cat|err|title|name|bad)\.[a-z]")
    }
    Set-Client @{ account = 'B'; slots = 9 }
    $null = & $undo $r

    Set-Client @{ account = 'B'; slots = 9; ignore = @('pushToTalkTeamKey') }
    $r = Get-Verdict (Set-Settings $all); $lang = 'en'
    Check 'hotkey that cannot be emptied: the report says so in words' ((Format-Report $r) -match '(evtPushToTalkTeam|Push to talk).*nothing')
    Set-Client @{ account = 'B'; slots = 9 }
    $null = & $undo $r

    Set-Client @{ account = 'B'; slots = 3 }
    $r = Get-Verdict (Set-Settings $all)
    Check 'no room for runes: each refused page is reported' (@($r.Errors).Count -eq 2)
    Set-Client @{ account = 'B'; slots = 9 }
    $null = & $undo $r

    Set-Client @{ account = 'A' }
    $r = Get-Verdict (Set-Settings $all)
    Check 'wrong account logged in: nothing is written' ($r.Kind -eq 'impossible' -and (Get-State).intactA)

    # LoL's original hotkeys, shown when Riot's server didn't answer.
    $factory = @{}
    foreach ($p in $defaultKeys.PSObject.Properties) { $factory["keys|$($p.Name)"] = if ($p.Value -in 'true', 'false') { $p.Value } else { "`"$($p.Value)`"" } }
    $factory['keys|GameEvents.evtCastAvatarSpell1'] = '"[D]"'; $factory['keys|GameEvents.evtSelfCastSpell1'] = '"[Alt] [q],"'; $factory['keys|GameEvents.evtPushToTalk'] = '""'
    $mine = $factory.Clone()
    foreach ($n in 1..4) { $mine["keys|GameEvents.evtCastSpell$n"] = '""'; $mine["keys|GameEvents.evtSmartCastSpell$n"] = '"[q]"' }
    Check 'the original hotkeys of LoL are recognised, changed ones are not' ((Test-Defaults $factory) -and -not (Test-Defaults $mine) -and -not (Test-Defaults @{}))

    # Updates, with a pretend GitHub: Get-Web copies local files instead.
    $realWeb = ${function:Get-Web}
    $self = "$work/my tool.exe"
    [IO.File]::WriteAllText("$work/web.exe", 'new'); [IO.File]::WriteAllText($self, 'old')
    $hash = 'sha256:' + (Get-FileHash "$work/web.exe" -Algorithm SHA256).Hash.ToLower()
    function Get-Web($Url, $OutFile) {
        $to = [IO.Path]::Combine([IO.Path]::GetTempPath(), $OutFile)
        Copy-Item "$work/$(if ($OutFile -like '*.exe') { 'web.exe' } else { 'web.json' })" $to -Force
        $to
    }
    function Set-Release($Tag, $Digest, $From) {
        $assets = @(if ($Digest) { @{ name = 'LoL-Settings-Transfer.exe'; digest = $Digest; browser_download_url = "$From/releases/download/$Tag/LoL-Settings-Transfer.exe" } })
        [IO.File]::WriteAllText("$work/web.json", (ConvertTo-Json @{ tag_name = $Tag; assets = $assets } -Depth 5))
    }
    $home1 = "https://github.com/$updateRepo"
    Set-Release 'v1.10' $hash $home1; $new = Find-Update
    Check 'update: a newer version is found' ($new.Version -eq '1.10' -and $new.Page -eq "$home1/releases/tag/v1.10")
    Set-Release "v$appVersion" $hash $home1; $same = Find-Update
    Set-Release 'v0.9' $hash $home1; $older = Find-Update
    Set-Release 'v2.0' '' $home1; $noFile = Find-Update
    Set-Release 'v2.0' $hash 'https://github.com/someone/else'; $elsewhere = Find-Update
    Check 'update: same, older, unfinished or foreign versions are not offered' (-not ($same -or $older -or $noFile -or $elsewhere))
    $said = try { $null = Save-Update @{ Url = 'x'; Hash = 'sha256:' + '0' * 64 } $self } catch { $_.Exception.Message }
    Check 'update: a file that does not match is refused, the old version stays' ($said -eq (M 'x.badfile') -and [IO.File]::ReadAllText($self) -eq 'old' -and -not (Test-Path "$self.new"))
    $threw = try { Install-Update "$work/nothing.new" $self; $false } catch { $true }
    Check 'update: a failed replacement brings the old version back' ($threw -and [IO.File]::ReadAllText($self) -eq 'old')
    Install-Update (Save-Update $new $self) $self
    Check 'update: the new version takes the place and the name of the old one' ([IO.File]::ReadAllText($self) -eq 'new' -and @(Get-ChildItem $work -Filter 'my tool.exe*').Count -eq 1)
    # The real GitHub, with a large public project. Shared machines may be refused by GitHub: then it does not count.
    if ($env:OS -eq 'Windows_NT') {
        ${function:Get-Web} = $realWeb; $mine = $updateRepo; $updateRepo = 'notepad-plus-plus/notepad-plus-plus'
        try { $real = Find-Update; Check 'update: the real GitHub answers as expected' ([version]$real.Version -gt [version]'2.0') } catch { "skipped update: the real GitHub ($($_.Exception.Message))" }
        $updateRepo = $mine
    }

    $missing = 0
    foreach ($lang in @($languages.Keys)) {
        foreach ($id in @($strings.Keys)) {
            $last = -1; foreach ($m in [regex]::Matches(($strings[$id] -join ' '), '\{(\d)\}')) { $last = [Math]::Max($last, [int]$m.Groups[1].Value) }
            $values = @(); for ($i = 0; $i -le $last; $i++) { $values += $i + 1 }
            if ("$(L $id @values)" -match '\{\d\}|\||^$') { $missing++ }
        }
    }
    Check "every text in every language ($($strings.Count) x $($languages.Count))" ($missing -eq 0)
} finally {
    Stop-Process -Id $client.Id -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
if ($script:failed) { "$($script:failed) failed"; exit 1 }
'All good.'
