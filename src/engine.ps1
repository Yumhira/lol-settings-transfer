<# :
@echo off
set "SELF=%~f0"
start "" powershell -NoProfile -STA -WindowStyle Hidden -Command ". ([scriptblock]::Create((Get-Content -LiteralPath $env:SELF -Raw -Encoding UTF8)))"
exit /b
#>
# Copie les réglages et raccourcis clavier LoL d'un compte à un autre, via l'API locale du client.
# Aucun mot de passe n'est demandé : c'est toi qui te connectes dans le client.

# Partagé par la fenêtre et par le fil de travail (qui parle au client sans figer la fenêtre).
$engine = {
$ErrorActionPreference = 'Stop'
$appName = 'LoL - Settings Transfer'
$appVersion = '1.1'
$updateRepo = 'Yumhira/lol-settings-transfer'
# Vide si le dossier Documents est introuvable (redirection cassée) : on garde alors tout à côté de l'outil.
$documents = [Environment]::GetFolderPath('MyDocuments')
if (-not $documents) { $documents = Split-Path -Parent $env:SELF }
$backupRoot = Join-Path $documents $appName
$kinds = 'game-settings', 'input-settings'
$categories = 'keys', 'mouse', 'minimap', 'camera', 'sound', 'interface', 'runes', 'sets'
$lists = 'runes', 'sets'
# Les touches d'origine de LoL, sans celles qui sont vides.
$defaultKeys = @'
@@DEFAULT_KEYS@@
'@ | ConvertFrom-Json

# Un message est gardé sous forme codée (identifiant et valeurs) et traduit à l'affichage : changer de langue retraduit tout, rapport compris.
# Seule la dernière valeur peut elle-même contenir un message avec des valeurs.
function M($Id) { [string][char]30 + ((@($Id) + $args) -join [char]31) }

function Get-Lockfile {
    $dirs = @()
    try {
        $dirs += Get-CimInstance Win32_Process -Filter "Name='LeagueClientUx.exe' OR Name='LeagueClient.exe'" |
            Where-Object ExecutablePath | ForEach-Object { Split-Path -Parent $_.ExecutablePath }
    } catch { $dirs = @() }
    # ExecutablePath est vide si le client tourne en administrateur : on lit alors le dossier d'installation.
    $meta = "$env:ProgramData\Riot Games\Metadata\league_of_legends.live\league_of_legends.live.product_settings.yaml"
    if (Test-Path -LiteralPath $meta) {
        if ((Get-Content -LiteralPath $meta -Raw -Encoding UTF8) -match 'product_install_full_path:\s*"?([^"\r\n]+)') { $dirs += $Matches[1].Trim() }
    }
    $dirs += 'C:\Riot Games\League of Legends'
    foreach ($d in $dirs) {
        $f = [IO.Path]::Combine($d, 'lockfile')
        if (Test-Path -LiteralPath $f) { return $f }
    }
    throw (M 'x.noclient')
}

# OutFile est relatif au dossier courant : curl.exe gère mal les chemins accentués.
function Invoke-Lcu($Method, $Path, $Body, $OutFile) {
    # Relu à chaque appel : le port et le jeton changent quand on change de compte.
    $null, $null, $port, $token, $null = (Get-Content -LiteralPath (Get-Lockfile) -Raw).Trim() -split ':'
    # -k : le certificat du client est auto-signé, et on ne parle qu'à cette machine.
    $curlArgs = '-sk', '--noproxy', '127.0.0.1', '-m', '15', '-u', "riot:$token", '-X', $Method,
        '-H', 'Content-Type: application/json', '-w', '\n%{http_code}'
    if ($OutFile) { $curlArgs += '-o', $OutFile }
    $temp = [IO.Path]::GetTempPath()
    Push-Location -LiteralPath $temp
    try {
        if ($Body) {
            [IO.File]::WriteAllText([IO.Path]::Combine($temp, 'lol-transfert-corps.json'), $Body)
            $curlArgs += '--data-binary', '@lol-transfert-corps.json'
        }
        $out = @(& curl.exe @curlArgs "https://127.0.0.1:$port$Path")
    } finally { Pop-Location }
    $answer = ($out | Select-Object -SkipLast 1) -join "`n"
    if ($out[-1] -eq '000') { throw (M 'x.noreply' "$Method $Path") }
    if ($out[-1] -notmatch '^2\d\d$') { throw (M 'x.refused' $out[-1] "$Method $Path $($answer.Substring(0, [Math]::Min(300, $answer.Length)))") }
    $answer
}

function Get-Me { Invoke-Lcu GET '/lol-summoner/v1/current-summoner' | ConvertFrom-Json }

# Le client relit 0.13 comme 0.12999999523162842 ou 0.12999999523162845, et « aucune touche » s'écrit de trois façons (null, vide, <Unbound>) : même réglage.
function ConvertTo-Comparable($Value) {
    if ($null -eq $Value -or $Value -match '^(\[<Unbound>\],?)+$') { return '""' }
    if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) { return [Math]::Round([double]$Value, 4).ToString([Globalization.CultureInfo]::InvariantCulture) }
    ConvertTo-Json $Value -Compress -Depth 20
}

function ConvertTo-Flat($Json) {
    $flat = @{}
    foreach ($section in ($Json | ConvertFrom-Json).PSObject.Properties) {
        foreach ($p in $section.Value.PSObject.Properties) { $flat["$($section.Name).$($p.Name)"] = ConvertTo-Comparable $p.Value }
    }
    $flat
}

# "[Ctrl][q],[<Unbound>]" devient "CTRL+Q". Un sort en lancement rapide a sa touche dans un autre raccourci : on prend le premier qui en a une.
function Get-Keys($InputJson) {
    $events = ($InputJson | ConvertFrom-Json).GameEvents
    foreach ($n in 'Spell1', 'Spell2', 'Spell3', 'Spell4', 'AvatarSpell1', 'AvatarSpell2') {
        $bound = foreach ($kind in 'evtCast', 'evtSmartCastWithIndicator', 'evtSmartCast') {
            "$($events."$kind$n")" -split '(?<=\]),(?=\[)' | Where-Object { $_ -and $_ -notmatch '<Unbound>' }
        }
        if ($bound) { (@($bound)[0] -replace '\]\s*\[', '+' -replace '^\[|\],?$', '').ToUpper() } else { '-' }
    }
}

# PowerShell 5.1 renvoie un tableau JSON en un seul bloc : on le déroule.
function Read-List($Json) { $all = $Json | ConvertFrom-Json; foreach ($one in $all) { $one } }

# Une page de runes ou un set se reconnaît à son contenu : l'identifiant change d'un compte à l'autre.
function Get-RuneKey($Page) { "$($Page.name) ($($Page.primaryStyleId)/$($Page.subStyleId): $($Page.selectedPerkIds -join ' '))" }
function Get-SetKey($Set) {
    $blocks = foreach ($b in $Set.blocks) { "$($b.type)=$(($b.items | ForEach-Object { "$($_.id)x$($_.count)" }) -join ' ')" }
    "$($Set.title) ($($Set.associatedChampions -join ' ')/$($Set.associatedMaps -join ' '): $($blocks -join ', '))"
}
# Sans les pages toutes faites de Riot ni les pages temporaires.
function Get-OwnPages($Json) { Read-List $Json | Where-Object { $_.isEditable -and -not $_.isTemporary } }

# Tout ce que le compte connecté contient, tel que le client le renvoie.
function Get-Texts($Me) {
    $texts = @{}
    foreach ($k in $kinds) { $texts[$k] = Invoke-Lcu GET "/lol-game-settings/v1/$k" }
    # Un compte tout neuf peut ne pas avoir de runes : ça ne doit pas bloquer le reste.
    try { $texts.runes = Invoke-Lcu GET '/lol-perks/v1/pages' } catch { $texts.runes = $null }
    try { $texts.sets = Invoke-Lcu GET "/lol-item-sets/v1/item-sets/$($Me.summonerId)/sets" } catch { $texts.sets = $null }
    $texts
}

function Save-Settings($Me, $Note, $Icon) {
    $name = "$(Get-Date -Format 'yyyy-MM-dd HH-mm-ss') $($Me.gameName)-$($Me.tagLine) $Note" -replace '[^\p{L}\p{N} _-]', ''
    $texts = Get-Texts $Me
    foreach ($k in $kinds) {
        if (-not (ConvertTo-Flat $texts[$k]).Count) { throw (M 'x.empty') }
    }
    try {
        $dir = (New-Item -ItemType Directory -Force -Path (Join-Path $backupRoot $name)).FullName
        foreach ($k in $texts.Keys) { if ($texts[$k]) { [IO.File]::WriteAllText([IO.Path]::Combine($dir, "$k.json"), $texts[$k]) } }
        if ($Icon) { [IO.File]::WriteAllBytes([IO.Path]::Combine($dir, 'icone.jpg'), $Icon) }
    } catch { throw (M 'x.folder' $_.Exception.Message) }
    $dir
}

function Read-Texts($Dir) {
    $texts = @{}
    foreach ($k in 'game-settings', 'input-settings', 'runes', 'sets') {
        $file = [IO.Path]::Combine($Dir, "$k.json")
        # Les sauvegardes des anciennes versions n'ont ni runes ni sets.
        $texts[$k] = if ($k -in $kinds -or (Test-Path -LiteralPath $file)) { [IO.File]::ReadAllText($file) }
    }
    $texts
}

function Get-Category($Key) {
    switch -Regex ($Key) {
        'MiniMap' { 'minimap'; break }
        '^Volume\.|EnableAudio|ThemeMusic' { 'sound'; break }
        'Camera|Scroll|Edgepan' { 'camera'; break }
        'Mouse|Cursor' { 'mouse'; break }
        default { 'interface' }
    }
}

# Tout à plat, rangé par catégorie : "Souris|General.GameMouseSpeed" = "9". Pour les runes et les sets, la valeur est le nom.
function Get-Flat($Texts) {
    $all = @{}
    $game = ConvertTo-Flat $Texts['game-settings']
    foreach ($key in $game.Keys) { $all["$(Get-Category $key)|$key"] = $game[$key] }
    $keys = ConvertTo-Flat $Texts['input-settings']
    foreach ($key in $keys.Keys) { $all["keys|$key"] = $keys[$key] }
    if ($Texts.runes) { foreach ($p in Get-OwnPages $Texts.runes) { $all["runes|$(Get-RuneKey $p)"] = $p.name } }
    if ($Texts.sets) { foreach ($i in ($Texts.sets | ConvertFrom-Json).itemSets) { $all["sets|$(Get-SetKey $i)"] = $i.title } }
    $all
}

# Seulement les réglages de jeu des catégories choisies.
function Select-Game($Json, $Cats) {
    $sections = foreach ($section in ($Json | ConvertFrom-Json).PSObject.Properties) {
        $pairs = foreach ($p in $section.Value.PSObject.Properties) {
            if ((Get-Category "$($section.Name).$($p.Name)") -in $Cats) { "$(ConvertTo-Json ([string]$p.Name)):$(ConvertTo-Json $p.Value -Compress -Depth 20)" }
        }
        if ($pairs) { "$(ConvertTo-Json ([string]$section.Name)):{$($pairs -join ',')}" }
    }
    "{$($sections -join ',')}"
}

# Quand le serveur de Riot ne répond pas à la connexion, LoL affiche ses touches d'origine à la place de celles du compte.
# Vrai si presque toutes les touches sont celles d'origine : quelques écarts suffisent si Riot en change une.
function Test-Defaults($Flat) {
    $seen = 0; $other = 0
    foreach ($key in @($Flat.Keys -like 'keys|*')) {
        $seen++
        $value = $Flat[$key].Trim('"').ToLower() -replace '\s|,$', ''
        if ($value -cne "$($defaultKeys.($key.Substring(5)))") { $other++ }
    }
    $seen -gt 100 -and $other -le 5
}

function Read-Source($Dir, $Name, $Tag, $Puuid) {
    $texts = Read-Texts $Dir
    $image = [IO.Path]::Combine($Dir, 'icone.jpg')
    @{ Icon = $(if (Test-Path -LiteralPath $image) { , [IO.File]::ReadAllBytes($image) }); Dir = $Dir; Name = $Name; Tag = $Tag; Puuid = $Puuid
       Keys = @(Get-Keys $texts['input-settings']); Flat = Get-Flat $texts; Has = @{ 'runes' = [bool]$texts.runes; 'sets' = [bool]$texts.sets } }
}

# L'icône d'invocateur vient du client lui-même. Sans elle, la fenêtre affiche l'initiale.
function Get-Icon($Id) {
    try {
        $null = Invoke-Lcu GET "/lol-game-data/assets/v1/profile-icons/$Id.jpg" '' 'lol-transfert-icone.jpg'
        , [IO.File]::ReadAllBytes([IO.Path]::Combine([IO.Path]::GetTempPath(), 'lol-transfert-icone.jpg'))
    } catch { $null }
}

function Assert-Same($Puuid) {
    try { $now = (Get-Me).puuid } catch { throw (M 'x.noaccount') }
    if ($now -ne $Puuid) { throw (M 'x.otheraccount') }
}

# Ajoute les pages manquantes. $Job.ClearRunes libère d'abord la place prise par les pages du compte B qui ne sont pas demandées.
function Set-Runes($Job, $Want, $Pages, $R) {
    $now = @{}
    foreach ($p in Get-OwnPages (Invoke-Lcu GET '/lol-perks/v1/pages')) { $now[(Get-RuneKey $p)] = $p }
    foreach ($key in @($now.Keys)) {
        if ($Want.ContainsKey("runes|$key") -or -not ($Job.ClearRunes -or $key -in $Job.DropRunes)) { continue }
        try {
            Assert-Same $Job.Me.puuid
            $null = Invoke-Lcu DELETE "/lol-perks/v1/pages/$($now[$key].id)"
            $R.Removed += M 'item.named' (M 'cat.runes') $now[$key].name
            $now.Remove($key)
        } catch { $R.Errors += M 'err.runedelete' $now[$key].name $_.Exception.Message }
    }
    foreach ($p in $Pages) {
        $key = Get-RuneKey $p
        if ($now.ContainsKey($key) -or -not $Want.ContainsKey("runes|$key")) { continue }
        try {
            Assert-Same $Job.Me.puuid
            $null = Invoke-Lcu POST '/lol-perks/v1/pages' ('{"name":' + (ConvertTo-Json ([string]$p.name)) + ",`"primaryStyleId`":$($p.primaryStyleId),`"subStyleId`":$($p.subStyleId),`"selectedPerkIds`":[$($p.selectedPerkIds -join ',')],`"current`":false}")
            $R.NewRunes += $key
            $now[$key] = $p
        } catch { $R.Errors += M 'err.runecreate' $p.name $_.Exception.Message }
    }
}

# Le client remplace toute la liste d'un coup : on repart de celle du compte B, lue juste avant, pour garder ses sets.
function Set-ItemSets($Job, $Want, $Sets, $R) {
    $path = "/lol-item-sets/v1/item-sets/$($Job.Me.summonerId)/sets"
    $now = Invoke-Lcu GET $path | ConvertFrom-Json
    if (-not $now.PSObject.Properties['itemSets']) { throw (M 'x.setslist') }
    $known = @{}; foreach ($i in $now.itemSets) { $known[(Get-SetKey $i)] = $true }
    $new = @($Sets | Where-Object { $Want.ContainsKey("sets|$(Get-SetKey $_)") -and -not $known.ContainsKey((Get-SetKey $_)) })
    $uids = @($new | ForEach-Object { $_.uid })
    $keep = @($now.itemSets | Where-Object { $_.uid -notin $uids -and (Get-SetKey $_) -notin $Job.DropSets })
    if (-not $new -and $keep.Count -eq @($now.itemSets).Count) { return }
    $list = @($keep) + $new | ForEach-Object { ConvertTo-Json $_ -Compress -Depth 20 }
    Assert-Same $Job.Me.puuid
    $null = Invoke-Lcu PUT $path "{`"accountId`":$($now.accountId),`"timestamp`":$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()),`"itemSets`":[$($list -join ',')]}"
    $R.NewSets += @($new | ForEach-Object { Get-SetKey $_ })
}

# Le chat vocal du client garde sa propre copie des touches pour parler. Après chaque écriture, il la remet et retire ces touches
# aux autres raccourcis qui s'en servent. On change donc sa copie. $Empty : comment écrire « aucune touche ».
function Set-Voice($Puuid, $Want, $Empty, $Log) {
    $path = '/lol-settings/v2/account/LCUPreferences/lol-premade-voice'
    # Une version du client sans ces adresses ne doit pas bloquer le reste : la vérification finale dira ce qu'il en est.
    try {
        $now = Invoke-Lcu GET $path | ConvertFrom-Json
        $data = @{}
        if ($now.data) { foreach ($p in $now.data.PSObject.Properties) { $data[$p.Name] = $p.Value } }
        $null = $Log.Add("voice before: $($data.pushToTalkKey) / $($data.pushToTalkTeamKey)")
        $todo = @{}
        foreach ($pair in ('evtPushToTalk', 'pushToTalkKey', 'gameClientUpdatedPTTKey'), ('evtPushToTalkTeam', 'pushToTalkTeamKey', 'gameClientUpdatedTeamPTTKey')) {
            $value = $Want["keys|GameEvents.$($pair[0])"]
            if ($null -eq $value -or ($data.ContainsKey($pair[1]) -and $value -ceq (ConvertTo-Comparable $data[$pair[1]]) -and -not $Empty)) { continue }
            $data[$pair[1]] = if ($value -eq '""') { $Empty } else { $value | ConvertFrom-Json }
            $todo[$pair[2]] = ConvertTo-Json ([string]$data[$pair[1]])
        }
        if (-not $todo.Count) { return }
        $version = if ($now.schemaVersion) { $now.schemaVersion } else { 1 }
        Assert-Same $Puuid
        $null = Invoke-Lcu PATCH $path "{`"data`":$(ConvertTo-Json $data -Compress -Depth 20),`"schemaVersion`":$version}"
        foreach ($name in $todo.Keys) {
            # Ce que le jeu envoie quand on change la touche en partie.
            try { $null = Invoke-Lcu POST "/lol-premade-voice/v1/$name" $todo[$name] } catch { $null = $Log.Add($_.Exception.Message) }
        }
        $after = (Invoke-Lcu GET $path | ConvertFrom-Json).data
        $null = $Log.Add("voice after: $($after.pushToTalkKey) / $($after.pushToTalkTeamKey)")
    } catch { $null = $Log.Add("voice: $($_.Exception.Message)") }
}

# Relit les touches jusqu'à ce qu'elles soient bonnes deux fois de suite, et réécrit celles qui n'ont pas suivi : le client en
# remet certaines un peu après. Une valeur vide peut aussi laisser l'ancienne touche : on écrit alors <Unbound>.
function Repair-Keys($Puuid, $Want, $Log) {
    $calm = 0
    for ($i = 1; $i -le 5 -and $calm -lt 2; $i++) {
        Start-Sleep -Milliseconds 700
        $now = ConvertTo-Flat (Invoke-Lcu GET '/lol-game-settings/v1/input-settings')
        $stuck = @($now.Keys | Where-Object { $null -ne $Want["keys|$_"] -and $Want["keys|$_"] -cne $now[$_] })
        if (-not $stuck) { $calm++; continue }
        $calm = 0
        $null = $Log.Add("round ${i}: $(($stuck | ForEach-Object { "$_ is $($now[$_]), want $($Want["keys|$_"])" }) -join '; ')")
        if ($stuck -like '*.evtPushToTalk*') { Set-Voice $Puuid $Want $(if ($i % 2) { '[<Unbound>]' } else { '' }) $Log }
        $sections = @{}
        foreach ($key in $stuck) {
            $section, $name = $key -split '\.', 2
            $value = if ($Want["keys|$key"] -eq '""') { '"[<Unbound>]"' } else { $Want["keys|$key"] }
            $sections[$section] = @($sections[$section] | Where-Object { $_ }) + ('"' + $name + '":' + $value)
        }
        $parts = foreach ($section in $sections.Keys) { '"' + $section + '":{' + ($sections[$section] -join ',') + '}' }
        Assert-Same $Puuid
        $null = Invoke-Lcu PATCH '/lol-game-settings/v1/input-settings' ('{' + ($parts -join ',') + '}')
    }
}

# Ne s'arrête pas à la première erreur : chaque partie est tentée, puis tout est relu et comparé.
# $Job : Dir, From, Me, Icon, Cats, Undo, Runes (pages choisies, $null pour toutes), ClearRunes, DropRunes, DropSets.
function Set-Settings($Job) {
    $r = New-Report $Job.From "$($Job.Me.gameName)#$($Job.Me.tagLine)"
    $r.Undo = [bool]$Job.Undo; $r.Me = $Job.Me; $r.Cats = $Job.Cats
    $puuid = $Job.Me.puuid
    try {
        Assert-Same $puuid
        $backup = Save-Settings $Job.Me 'before transfer' $Job.Icon
        $r.Backup = Split-Path -Leaf $backup; $r.BackupDir = $backup
        $before = Get-Flat (Read-Texts $backup)
        $texts = Read-Texts $Job.Dir
        $all = Get-Flat $texts
        $want = @{}
        foreach ($key in $all.Keys) {
            $cat, $name = $key -split '\|', 2
            if ($cat -notin $Job.Cats) { continue }
            if ($cat -eq 'runes' -and $null -ne $Job.Runes -and $name -notin $Job.Runes) { $r.Skipped += M 'item.named' (M 'cat.runes') $all[$key]; continue }
            $want[$key] = $all[$key]
        }
    } catch { $r.Errors += M 'err.step' (M 'step.prepare') $_.Exception.Message; return $r }
    if (-not $Job.Undo) {
        $r.Skipped = @(foreach ($cat in $categories) {
            if ($cat -in $Job.Cats) { continue }
            if ($cat -eq 'runes' -and $Job.Locked) { M 'skip.locked' (M "cat.$cat") }
            elseif (($cat -eq 'runes' -and -not $texts.runes) -or ($cat -eq 'sets' -and -not $texts.sets)) { M 'skip.missing' (M "cat.$cat") }
            else { M 'skip.off' (M "cat.$cat") }
        }) + $r.Skipped
    }

    $r.Started = $true
    $gameCats = @($categories | Where-Object { $_ -notin $lists -and $_ -ne 'keys' })
    $chosen = @($gameCats | Where-Object { $_ -in $Job.Cats })
    # Vérifié avant chaque écriture, pour ne jamais écrire sur un autre compte.
    if ($chosen) {
        try {
            $body = if ($chosen.Count -eq $gameCats.Count) { $texts['game-settings'] } else { Select-Game $texts['game-settings'] $chosen }
            Assert-Same $puuid; $null = Invoke-Lcu PATCH '/lol-game-settings/v1/game-settings' $body
        } catch { $r.Errors += M 'err.step' (M 'step.game') $_.Exception.Message }
    }
    if ('keys' -in $Job.Cats) {
        $log = New-Object Collections.ArrayList
        try {
            Set-Voice $puuid $want '' $log
            Assert-Same $puuid; $null = Invoke-Lcu PATCH '/lol-game-settings/v1/input-settings' $texts['input-settings']
            Repair-Keys $puuid $want $log
        } catch { $r.Errors += M 'err.step' (M 'cat.keys') $_.Exception.Message }
        # Gardé avec la sauvegarde, pour comprendre une touche qui ne suit pas.
        try { [IO.File]::WriteAllLines([IO.Path]::Combine($backup, 'keys-log.txt'), [string[]]$log) } catch { }
    }
    $r.Saved = $true
    if ($chosen -or 'keys' -in $Job.Cats) {
        try {
            Assert-Same $puuid
            if ((Invoke-Lcu POST '/lol-game-settings/v1/save') -eq 'false') { throw (M 'x.notsaved') }
        } catch { $r.Saved = $false; $r.Errors += M 'err.step' (M 'step.save') $_.Exception.Message }
    }
    if ('runes' -in $Job.Cats -and $texts.runes) {
        try { Assert-Same $puuid; Set-Runes $Job $want @(Get-OwnPages $texts.runes) $r } catch { $r.Errors += M 'err.step' (M 'cat.runes') $_.Exception.Message }
    }
    if ('sets' -in $Job.Cats -and $texts.sets) {
        try { Assert-Same $puuid; Set-ItemSets $Job $want @(($texts.sets | ConvertFrom-Json).itemSets) $r } catch { $r.Errors += M 'err.step' (M 'cat.sets') $_.Exception.Message }
    }
    try {
        Assert-Same $puuid
        $have = Get-Flat (Get-Texts $Job.Me)
    } catch { $r.Errors += M 'err.step' (M 'step.check') $_.Exception.Message; return $r }

    $r.Checked = $true
    foreach ($cat in $Job.Cats) {
        $row = @{ Cat = $cat; Total = 0; Ok = 0; Changed = 0 }
        foreach ($key in $want.Keys -like "$cat|*" | Sort-Object) {
            $row.Total++
            if ($want[$key] -ceq $have[$key]) {
                $row.Ok++
                if ($want[$key] -cne $before[$key]) { $row.Changed++ }
            } elseif ($cat -in $lists) { $r.Bad += M 'bad.absent' (M "cat.$cat") $want[$key] }
            else { $r.Bad += M 'bad.value' (M "cat.$cat") ($key -split '\|', 2)[1] (Format-Value $want[$key]) $(if ($have.ContainsKey($key)) { Format-Value $have[$key] } else { '-' }) }
        }
        if ($row.Total) { $r.Rows += $row }
        if ($cat -notin $lists) { $r.Extra += @($have.Keys -like "$cat|*" | Where-Object { -not $want.ContainsKey($_) } | Sort-Object | ForEach-Object { M 'item.setting' (M "cat.$cat") ($_ -split '\|', 2)[1] }) }
    }
    # Un set du compte B qui aurait disparu sans avoir été remplacé : ça ne doit jamais passer inaperçu.
    $lost = @($before.Keys -like 'sets|*' | Where-Object { -not $have.ContainsKey($_) -and ($_ -split '\|', 2)[1] -notin $Job.DropSets })
    foreach ($key in $lost) { $r.Removed += M 'removed.set' $before[$key] }
    $r
}

# 0.30000001192092896 devient 0.3 : l'écart vient du format du client, pas du réglage.
function Format-Value($Json) {
    if ($Json -eq '""') { return M 'val.none' }
    if ($Json -match '^-?\d+\.\d+$') { "$([Math]::Round([double]$Json, 4))" } else { $Json.Trim('"') }
}

function New-Report($From, $To) {
    @{ When = Get-Date; From = $From; To = $To; Started = $false; Checked = $false; Saved = $false; Undo = $false; Backup = ''; BackupDir = ''; Me = $null; Who = $null; Cats = @()
       Errors = @(); Bad = @(); Extra = @(); Rows = @(); Skipped = @(); Removed = @(); NewRunes = @(); NewSets = @() }
}

# Le niveau du rapport : ok, attention ou erreur. Les phrases sont faites à l'affichage.
function Get-Verdict($R) {
    $changed = 0; foreach ($row in $R.Rows) { $changed += $row.Changed }
    $R.Changed = $changed
    $R.Kind = if (-not $R.To) { 'copyfail' } elseif (-not $R.Started) { 'impossible' } elseif (-not $R.Checked) { 'interrupted' } elseif ($R.Bad -or $R.Errors) { 'incomplete' } else { 'ok' }
    $R.Level = switch ($R.Kind) { 'ok' { 'ok' } 'incomplete' { 'attention' } default { 'erreur' } }
    # Annuler n'a de sens que s'il y a une sauvegarde et que quelque chose a pu bouger.
    $R.CanUndo = [bool]($R.Started -and $R.BackupDir -and -not $R.Undo -and ($changed -or $R.Removed -or $R.Errors -or $R.Bad -or -not $R.Checked))
    $R
}

# ---------- mises à jour ----------
# OutFile est créé dans le dossier temporaire.
function Get-Web($Url, $OutFile, $Seconds) {
    Push-Location -LiteralPath ([IO.Path]::GetTempPath())
    try {
        & curl.exe -sfL --proto '=https' --proto-redir '=https' -m $Seconds -A $appName -o $OutFile $Url
        if ($LASTEXITCODE) { throw "curl $LASTEXITCODE" }
    } finally { Pop-Location }
    [IO.Path]::Combine([IO.Path]::GetTempPath(), $OutFile)
}

# La dernière version publiée, si elle est plus récente que celle-ci. Une version dont le .exe n'est pas encore en ligne ne compte pas.
function Find-Update {
    $last = [IO.File]::ReadAllText((Get-Web "https://api.github.com/repos/$updateRepo/releases/latest" 'lol-transfert-maj.json' 10)) | ConvertFrom-Json
    if ($last.tag_name -notmatch '^v?(\d+(\.\d+){1,3})$' -or [version]$Matches[1] -le [version]$appVersion) { return }
    $version = $Matches[1]
    $file = @($last.assets | Where-Object { $_.name -like '*.exe' })[0]
    if ("$($file.digest)" -notmatch '^sha256:[0-9a-f]{64}$' -or -not "$($file.browser_download_url)".StartsWith("https://github.com/$updateRepo/releases/download/", [StringComparison]::Ordinal)) { return }
    @{ Version = $version; Url = $file.browser_download_url; Hash = $file.digest; Page = "https://github.com/$updateRepo/releases/tag/$($last.tag_name)" }
}

# Télécharge et vérifie la nouvelle version, puis la pose à côté de l'ancienne. Rien n'est encore remplacé.
function Save-Update($Update, $Self) {
    $file = Get-Web $Update.Url 'lol-transfert-maj.exe' 180
    try {
        if ("sha256:$((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash)" -ne $Update.Hash) { throw (M 'x.badfile') }
        [IO.File]::Copy($file, "$Self.new", $true)
    } finally { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }
    "$Self.new"
}

# Le lanceur ne reste pas ouvert : son fichier peut être remplacé pendant que l'outil tourne. En cas d'échec, l'ancien revient.
function Install-Update($New, $Self) {
    if (Test-Path -LiteralPath "$Self.old") { Remove-Item -LiteralPath "$Self.old" -Force }
    [IO.File]::Move($Self, "$Self.old")
    try { [IO.File]::Move($New, $Self) } catch { [IO.File]::Move("$Self.old", $Self); throw }
    Remove-Item -LiteralPath "$Self.old" -Force -ErrorAction SilentlyContinue
}

function Get-Live($Previous) {
    try { $me = Get-Me } catch { return @{ Title = M 'live.none'; Msg = M 'live.open' } }
    try {
        # Pendant une partie, le jeu réécrit ses réglages à la fin et annulerait le transfert.
        if ((Invoke-Lcu GET '/lol-gameflow/v1/gameflow-phase').Trim('"') -notin 'None', 'Lobby') { return @{ Title = M 'live.game'; Msg = M 'live.gamehint' } }
        if ((Invoke-Lcu GET '/lol-game-settings/v1/ready') -ne 'true') { return @{ Title = M 'live.loading'; Msg = M 'live.reading' } }
        if ($Previous.Me.puuid -eq $me.puuid) { return $Previous }
        $texts = Get-Texts $me
        # Place restante pour les pages de runes. Inconnue : on tente, et le rapport dira ce qui n'est pas passé.
        $room = $null; $slots = $null; $locked = $false
        try {
            $inventory = Invoke-Lcu GET '/lol-perks/v1/inventory' | ConvertFrom-Json
            $slots = [int]$inventory.ownedPageCount
            $room = [Math]::Max(0, $slots - @(Get-OwnPages $texts.runes).Count)
            $locked = $inventory.isCustomPageCreationUnlocked -eq $false
        } catch { $room = $null }
        $flat = Get-Flat $texts
        @{ Me = $me; Name = $me.gameName; Tag = "#$($me.tagLine)"; Keys = @(Get-Keys $texts['input-settings']); Flat = $flat; Defaults = Test-Defaults $flat; Icon = Get-Icon $me.profileIconId
           Has = @{ 'runes' = [bool]$texts.runes; 'sets' = [bool]$texts.sets }; Room = $room; Slots = $slots; Locked = $locked }
    } catch { @{ Title = M 'live.loading'; Msg = M 'live.starting' } }
}
}

$worker = {
while (-not $sync.Stop) {
    if ($cmd = $sync.Command) {
        $sync.Command = $null
        if ($cmd.Do -eq 'copier') {
            $name = "$($cmd.Me.gameName)#$($cmd.Me.tagLine)"
            try {
                Assert-Same $cmd.Me.puuid
                $dir = Save-Settings $cmd.Me 'source' $cmd.Icon
                $sync.Result = @{ Source = Read-Source $dir $cmd.Me.gameName "#$($cmd.Me.tagLine)" $cmd.Me.puuid }
            } catch {
                $failed = New-Report $name ''
                $failed.Errors += $_.Exception.Message
                $failed.Who = @{ Name = $cmd.Me.gameName; Icon = $cmd.Icon }
                $sync.Result = @{ Report = Get-Verdict $failed }
            }
        } else {
            try { $report = Set-Settings $cmd }
            catch { $report = New-Report $cmd.From "$($cmd.Me.gameName)#$($cmd.Me.tagLine)"; $report.Started = $true; $report.Errors += $_.Exception.Message }
            $report.Who = @{ Name = $cmd.Me.gameName; Icon = $cmd.Icon }
            $sync.Live = Get-Live
            $sync.Result = @{ Report = Get-Verdict $report }
        }
    }
    $sync.Live = Get-Live $sync.Live
    for ($i = 0; $i -lt 10 -and -not $sync.Command -and -not $sync.Stop; $i++) { Start-Sleep -Milliseconds 150 }
}
}

