$lang = 'en'

# Traduit un message codé. « singulier|pluriel » se choisit sur la première valeur.
function T($Text) {
    $Text = "$Text"
    $at = $Text.IndexOf([char]30)
    if ($at -lt 0) { return $Text }
    if ($at) { return $Text.Substring(0, $at) + (T $Text.Substring($at)) }
    $id, $rest = $Text.Substring(1).Split([char[]]@([char]31), 2)
    if (-not $strings[$id]) { return $id }
    $template = $strings[$id][@($languages.Keys).IndexOf($lang)]
    $count = @([regex]::Matches($template, '\{(\d)\}') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Unique).Count
    if (-not $count) { return $template }
    $values = @("$rest".Split([char[]]@([char]31), $count) | ForEach-Object { T $_ })
    if ($template.Contains('|')) {
        $n = [int]$values[0]
        $many = if ($lang -in 'fr', 'pt') { $n -gt 1 } else { $n -ne 1 }
        $template = $template.Split('|')[[int]$many]
    }
    [string]::Format($template, [object[]]$values)
}
function L { T (M @args) }

function Format-Row($Row) {
    if (-not $Row.Changed) { return L 'row.none' $Row.Ok $Row.Total }
    L $(if ($Row.Cat -in $lists) { 'row.added' } else { 'row.changed' }) $Row.Changed $Row.Ok $Row.Total
}

function Get-Total($R, $What) { $n = 0; foreach ($row in $R.Rows) { $n += $row[$What] }; $n }

function Get-Title($R) {
    if ($R.Undo) { return L "undo.$($R.Kind)" }
    if ($R.Kind -eq 'incomplete' -and (Get-Total $R 'Ok') -ge 0.9 * (Get-Total $R 'Total') -and $R.Rows) { return L 'title.almost' }
    L "title.$($R.Kind)"
}

function Get-Summary($R) {
    if ($R.Kind -in 'copyfail', 'impossible', 'interrupted') { return L "sum.$($R.Kind)" }
    $sum = @{ settings = 0; runes = 0; sets = 0 }
    foreach ($row in $R.Rows) { $sum[$(if ($row.Cat -in $lists) { $row.Cat } else { 'settings' })] += $row.Ok }
    $parts = @(foreach ($k in 'settings', 'runes', 'sets') { if ($sum[$k]) { L "n.$k" $sum[$k] } })
    $done = if ($parts.Count -gt 1) { "$($parts[0..($parts.Count - 2)] -join ', ') $(L 'and') $($parts[-1])" } elseif ($parts) { $parts[0] } else { L 'sum.nothing' }
    $text = if ($R.Kind -eq 'incomplete') { "$(L 'sum.inplace' $done) $(if ($R.Bad) { L 'sum.bad' $R.Bad.Count } else { L 'sum.step' })" }
        elseif ($R.Undo) { L 'sum.undone' $done }
        elseif ($R.Changed) { "$(L 'sum.inplace' $done) $(L 'sum.changes' $R.Changed)" }
        else { L 'sum.same' $done }
    if (-not $R.Saved) { $text += " $(L 'sum.unsaved')" }
    $text
}

# Une page de runes refusée par le client est déjà expliquée dans les erreurs : pas besoin de la redire absente.
function Get-Problems($R) {
    $refused = @($R.Errors | Where-Object { $_.StartsWith((M 'err.runecreate' ''), [StringComparison]::Ordinal) } | ForEach-Object { M 'bad.absent' (M 'cat.runes') $_.Split([char]31)[1] })
    @($R.Errors) + @($R.Bad | Where-Object { $_ -notin $refused }) | Where-Object { $_ }
}

# Liés au compte, mais absents de l'API du client : vérifié en comparant avec PersistedSettings.json (client 16.24).
function Get-Manual { (L 'manual') -split '; ' }

function Format-Report($R) {
    $list = { param($Id, $Items) ''; (L $Id).ToUpper(); foreach ($i in $Items) { "- $(T $i)" } }
    $lines = @((L 'rep.header'), (Get-Title $R), (Get-Summary $R), '', (L 'rep.date' $R.When.ToString('yyyy-MM-dd HH:mm:ss')), (L 'rep.a' (T $R.From)))
    if ($R.To) { $lines += L 'rep.b' $R.To }
    $good = @($R.Rows | Where-Object { $_.Ok } | ForEach-Object { L 'err.step' (L "cat.$($_.Cat)") (Format-Row $_) })
    $lines += & $list 'rep.good' $(if ($good) { $good } else { L 'rep.nothinggood' })
    $problems = @(Get-Problems $R)
    $lines += & $list 'rep.bad' $(if ($problems) { $problems } else { L 'rep.nothingbad' })
    if ($R.Skipped) { $lines += & $list 'rep.skipped' $R.Skipped }
    if ($R.Removed) { $lines += & $list 'rep.removed' $R.Removed }
    if ($R.Extra) { $lines += & $list 'rep.extra' $R.Extra }
    if ($R.Started -and -not $R.Undo) { $lines += & $list 'rep.manual' (Get-Manual) }
    if ($R.Backup) { $lines += '', (L 'rep.backup' $R.Backup) }
    $lines += '', (L 'rep.system' ([Environment]::OSVersion.Version) $PSVersionTable.PSVersion "$appName $appVersion")
    $lines -join "`r`n"
}

# Chercher les nouvelles versions au lancement : oui, sauf si on l'a désactivé.
function Get-SavedUpdates {
    try { ([IO.File]::ReadAllText([IO.Path]::Combine($backupRoot, 'settings.json')) | ConvertFrom-Json).updates -ne $false } catch { $true }
}

# La langue choisie, gardée à côté des sauvegardes.
function Get-SavedLanguage {
    try { $saved = ([IO.File]::ReadAllText([IO.Path]::Combine($backupRoot, 'settings.json')) | ConvertFrom-Json).language } catch { $saved = '' }
    if ($languages.Contains("$saved")) { "$saved" } else { 'en' }
}
function Save-Choices {
    try {
        $null = New-Item -ItemType Directory -Force -Path $backupRoot
        [IO.File]::WriteAllText([IO.Path]::Combine($backupRoot, 'settings.json'), (ConvertTo-Json @{ language = $lang; updates = $updates }))
    } catch { }
}

# Les versions d'avant gardaient les sauvegardes à côté de l'outil : on les range dans Documents.
function Move-OldSaves {
    $old = Join-Path (Split-Path -Parent $env:SELF) 'Sauvegardes LoL'
    if (-not (Test-Path -LiteralPath $old)) { return }
    try {
        $null = New-Item -ItemType Directory -Force -Path $backupRoot
        foreach ($d in Get-ChildItem -LiteralPath $old -Directory) {
            $to = Join-Path $backupRoot $d.Name
            if (Test-Path -LiteralPath $to) { continue }
            # D'un disque à l'autre, Windows ne sait pas déplacer un dossier : on copie, et l'original reste.
            try { [IO.Directory]::Move($d.FullName, $to) } catch { Copy-Item -LiteralPath $d.FullName -Destination $to -Recurse }
        }
        if (-not (Get-ChildItem -LiteralPath $old -Force)) { Remove-Item -LiteralPath $old }
    } catch { }
}

