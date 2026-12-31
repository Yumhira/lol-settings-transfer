try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    . $engine
    $lang = Get-SavedLanguage
    $updates = Get-SavedUpdates
    Move-OldSaves
    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { throw (M 'x.curl') }

    $window = [Windows.Markup.XamlReader]::Parse($xaml)
    # Même dessin que l'icône du .exe : les deux comptes et le lien entre eux.
    $window.Icon = [Windows.Markup.XamlReader]::Parse('<DrawingImage xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"><DrawingImage.Drawing><DrawingGroup><GeometryDrawing Brush="#0B1833"><GeometryDrawing.Geometry><RectangleGeometry Rect="0,0,64,64" RadiusX="15" RadiusY="15"/></GeometryDrawing.Geometry></GeometryDrawing><GeometryDrawing Geometry="M19,30 C21,12 43,12 45,30"><GeometryDrawing.Pen><Pen Brush="#F0E6D2" Thickness="4.5"/></GeometryDrawing.Pen></GeometryDrawing><GeometryDrawing Brush="#C8AA6E"><GeometryDrawing.Geometry><EllipseGeometry Center="19,40" RadiusX="12" RadiusY="12"/></GeometryDrawing.Geometry></GeometryDrawing><GeometryDrawing Brush="#0AC8B9"><GeometryDrawing.Geometry><EllipseGeometry Center="45,40" RadiusX="12" RadiusY="12"/></GeometryDrawing.Geometry></GeometryDrawing></DrawingGroup></DrawingImage.Drawing></DrawingImage>')
    $ui = @{}
    # Les noms utilisés à l'intérieur des styles ne font pas partie de la fenêtre : FindName ne les trouve pas.
    foreach ($m in [regex]::Matches($xaml, 'x:Name="(\w+)"')) { if ($found = $window.FindName($m.Groups[1].Value)) { $ui[$m.Groups[1].Value] = $found } }

    $color = { param($Hex) [Windows.Media.BrushConverter]::new().ConvertFrom($Hex) }
    $grey = $window.FindResource('Gris'); $gold = $window.FindResource('Or'); $teal = $window.FindResource('Vert'); $card = $window.FindResource('Carte')
    $drawings = @{
        keys = 'M3,5 h14 v10 h-14 z M6,8.5 h0.1 M10,8.5 h0.1 M14,8.5 h0.1 M7,12 h6'
        mouse = 'M10,2.5 A4.5,4.5 0 0 1 14.5,7 V13 A4.5,4.5 0 0 1 5.5,13 V7 A4.5,4.5 0 0 1 10,2.5 z M10,6 v2.5'
        minimap = 'M3,5 L7.5,3 L12.5,5 L17,3 V15 L12.5,17 L7.5,15 L3,17 z M7.5,3 V15 M12.5,5 V17'
        camera = 'M2.5,6 h10 v8 h-10 z M12.5,9 l5,-2.5 v7 l-5,-2.5'
        sound = 'M3,8 v4 h3 l4,3.5 v-11 l-4,3.5 z M13,7.5 A3.5,3.5 0 0 1 13,12.5 M15.5,5 A7,7 0 0 1 15.5,15'
        interface = 'M3,4 h14 v12 h-14 z M3,8 h14 M8,8 v8'
        runes = 'M10,2.5 L16.5,10 L10,17.5 L3.5,10 z M10,6.5 v7'
        sets = 'M4,7 h12 l-1,10 h-10 z M7,7 A3,3 0 0 1 13,7'
    }

    function New-Text($Text, $Size, $Brush, $Bold) {
        $t = New-Object Windows.Controls.TextBlock -Property @{ Text = $Text; FontSize = $Size; TextWrapping = 'Wrap' }
        if ($Brush) { $t.Foreground = $Brush }
        if ($Bold) { $t.FontWeight = 'Bold' }
        $t
    }

    # Une icône de compte : l'anneau, le rond (image ou initiale).
    foreach ($a in ('Av1', $gold, 8), ('Av2A', $gold, 7), ('Av2B', $teal, 7), ('Av3A', $gold, 5), ('Av3B', $teal, 5), ('Av4', $null, 0)) {
        $size = $ui[$a[0]].Width
        $null = $ui[$a[0]].Children.Add((New-Object Windows.Shapes.Ellipse -Property @{ Margin = $(if ($a[2]) { $a[2] - 1 } else { 0 }) }))
        if ($a[2]) { $null = $ui[$a[0]].Children.Add((New-Object Windows.Shapes.Ellipse -Property @{ Stroke = $a[1]; StrokeThickness = $a[2] })) }
        else { $null = $ui[$a[0]].Children.Add((New-Object Windows.Controls.Grid)) }
        $null = $ui[$a[0]].Children.Add((New-Object Windows.Controls.TextBlock -Property @{ FontSize = $size * 0.36; FontWeight = 'Bold'; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center' }))
    }
    function New-ImageBrush([byte[]]$Bytes) {
        $image = New-Object Windows.Media.Imaging.BitmapImage
        $image.BeginInit()
        $image.CacheOption = 'OnLoad'
        $image.StreamSource = New-Object IO.MemoryStream (, $Bytes)
        $image.EndInit()
        New-Object Windows.Media.ImageBrush $image
    }
    # Tant qu'aucun compte n'est détecté : src/no-account.jpg, glissée ici par build.py.
    $nobody = New-ImageBrush ([Convert]::FromBase64String('@@NO_ACCOUNT@@'))

    function Set-Avatar($Name, $Account) {
        $fill, $null, $letter = $ui[$Name].Children
        $brush = if ($Account.Name) { $card } else { $nobody }
        $letter.Text = if ($Account.Name) { $Account.Name.Substring(0, 1).ToUpper() } else { '' }
        if ($Account.Icon) { try { $brush = New-ImageBrush $Account.Icon; $letter.Text = '' } catch { } }
        $fill.Fill = $brush
    }

    $boxes = @{}
    foreach ($cat in $categories) {
        $i = $boxes.Count
        $text = New-Object Windows.Controls.StackPanel
        $null = $text.Children.Add((New-Text '' 15 $window.FindResource('Texte') $true))
        $null = $text.Children.Add((New-Text '' 13 $grey))
        $warm = ($i + [Math]::Floor($i / 2)) % 2 -eq 0
        $box = New-Object Windows.Controls.CheckBox -Property @{ Style = $window.FindResource('Tuile'); IsChecked = $true; Tag = $drawings[$cat]; Content = $text
            Foreground = & $color $(if ($warm) { '#E6CD98' } else { '#7FEAE0' }); BorderBrush = & $color $(if ($warm) { '#3A3524' } else { '#0F4353' }) }
        $box.Add_Click({ $script:shown = $null; Update-View })
        $boxes[$cat] = $box
        $null = $ui.Tiles.Children.Add($box)
    }
    # Les instructions : des ronds numérotés reliés par un trait. Or pour le compte A, bleu-vert pour le compte B.
    foreach ($i in 1..5) {
        $a = $i -le 2
        $rail = New-Object Windows.Controls.Grid -Property @{ Width = 42; Margin = '0,0,20,0' }
        if ($i -lt 5) { $null = $rail.Children.Add((New-Object Windows.Shapes.Rectangle -Property @{ Width = 2; Fill = & $color '#24407A'; HorizontalAlignment = 'Center'; Margin = '0,42,0,0' })) }
        $null = $rail.Children.Add((New-Object Windows.Controls.Border -Property @{ Width = 42; Height = 42; CornerRadius = 21; Background = & $color $(if ($a) { '#3A3524' } else { '#0F4353' }); VerticalAlignment = 'Top'
            Child = New-Object Windows.Controls.TextBlock -Property @{ Text = "$i"; FontSize = 17; Foreground = & $color $(if ($a) { '#E6CD98' } else { '#7FEAE0' }); FontWeight = 'Bold'; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center' } }))
        $words = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,1,0,26' }
        $null = $words.Children.Add((New-Text '' 17 $null $true))
        $more = New-Text '' 14 $grey; $more.LineHeight = 21; $more.Margin = '0,4,0,0'
        $null = $words.Children.Add($more)
        $row = New-Object Windows.Controls.DockPanel
        $null = $row.Children.Add($rail)
        $null = $row.Children.Add($words)
        $null = $ui.HelpList.Children.Add($row)
    }
    foreach ($code in $languages.Keys) { $null = $ui.Language.Items.Add((New-Object Windows.Controls.ComboBoxItem -Property @{ Content = $languages[$code]; Tag = $code })) }

    $sync = [hashtable]::Synchronized(@{ Live = @{ Title = M 'live.none'; Msg = M 'live.open' } })
    $source = $null
    # Pendant un travail : le titre à afficher. $busy est vrai aussi pendant la copie du compte A.
    $busy = $false
    $work = $null
    # Le rapport est-il à l'écran ? Et le dernier, gardé pour y revenir.
    $reading = $false
    $lastReport = $null
    $shown = $null
    $step = 0
    $toastEnd = $null
    $animate = [Windows.SystemParameters]::ClientAreaAnimation

    # Tous les textes fixes. Le reste est refait par Update-View et Show-Report.
    function Update-Texts {
        $ui.Credit.Text = L 'credit' $appVersion
        $ui.Language.Tag = $languages[$lang]
        $names = [Windows.Automation.AutomationProperties]
        $names::SetName($ui.Language, (L 'lang')); $names::SetName($ui.BtnMin, (L 'btn.min')); $names::SetName($ui.BtnClose, (L 'btn.close')); $names::SetName($ui.Saves, (L 'btn.saves'))
        foreach ($pair in ('BtnFolder', 'btn.folder'), ('BtnHelp', 'btn.help'), ('BtnOther', 'btn.other'), ('BtnOther3', 'btn.other'), ('BtnHelpClose', 'help.ok'), ('BtnRunesCancel', 'cancel'), ('Nav1', 'nav.1'), ('Nav2', 'nav.2'), ('Nav3', 'nav.3'), ('Nav4', 'nav.4')) { $ui[$pair[0]].Content = L $pair[1] }
        foreach ($pair in ('Title3', 'three.title'), ('NoteB', 'note.b'), ('GoodTitle', 'rep.good'), ('HelpTitle', 'help.title'), ('HelpUndoTitle', 'help.undotitle'), ('HelpUndo', 'help.undo'), ('HelpLegal', 'help.legal'), ('RunesTitle', 'runes.title')) { $ui[$pair[0]].Text = L $pair[1] }
        foreach ($i in 1..5) { $words = $ui.HelpList.Children[$i - 1].Children[1].Children; $words[0].Text = L "help.title$i"; $words[1].Text = L "help.$i" }
        foreach ($cat in $categories) { $boxes[$cat].Content.Children[0].Text = L "cat.$cat"; $names::SetName($boxes[$cat], (L "cat.$cat")) }
        $ui.Saves.Tag = L 'btn.saves'
        $check = New-Object Windows.Controls.StackPanel
        $hint = New-Text (L 'upd.hint') 13 $grey; $hint.Margin = '0,4,0,0'; $hint.LineHeight = 19
        $null = $check.Children.Add((New-Text (L 'upd.check') 14)); $null = $check.Children.Add($hint)
        $ui.HelpUpdates.Content = $check; $names::SetName($ui.HelpUpdates, (L 'upd.check'))
        Update-Update
        $ui.Toast.Visibility = 'Collapsed'
        $ui.Runes.Visibility = 'Collapsed'
        Update-Saves
        if ($reading) { Show-Report $lastReport }
        $script:shown = $null
        Update-View
    }

    function Show-Toast($Text) {
        $ui.ToastText.Text = T $Text
        $ui.Toast.Visibility = 'Visible'
        $script:toastEnd = (Get-Date).AddSeconds(8)
    }

    # Les catégories cochées que le compte A contient vraiment.
    function Get-Chosen { @($categories | Where-Object { $boxes[$_].IsChecked -and $source.Has[$_] -ne $false }) }

    function Get-Missing($Cat, $Live) { @($source.Flat.Keys -like "$Cat|*" | Where-Object { $source.Flat[$_] -cne $Live.Flat[$_] }) }

    function Test-Ready { [bool]($source -and $sync.Live.Me -and $sync.Live.Me.puuid -ne $source.Puuid) }

    function Update-View {
        $live = $sync.Live
        if (-not $live) { return }
        # Rien n'a bougé depuis le dernier affichage : on ne redessine pas.
        if ($shown -and $shown[0] -eq $live -and $shown[1] -eq $source -and $shown[2] -eq $busy -and $shown[3] -eq $reading -and $shown[4] -eq $work) { return }
        $script:shown = $live, $source, $busy, $reading, $work

        $now = if ($reading) { 4 } elseif ($work) { 3 } elseif (-not $source) { 1 } elseif (Test-Ready) { 3 } else { 2 }
        # Les étapes en haut. On peut revenir au compte A et au choix, et retourner voir le dernier rapport.
        foreach ($i in 1..4) {
            $nav = $ui["Nav$i"]
            $back = -not $busy -and $i -ne $now -and (($i -eq 1 -and ($source -or $reading)) -or ($i -eq 3 -and $now -eq 4 -and $source) -or ($i -eq 4 -and $lastReport))
            $nav.Tag = if ($i -lt $now -and $source) { 'ok' } else { '' }
            $nav.Focusable = [bool]$back
            $nav.Cursor = if ($back) { 'Hand' } else { 'Arrow' }
            $nav.Background = if ($i -eq $now) { $card } else { [Windows.Media.Brushes]::Transparent }
            $nav.Foreground = if ($i -eq $now) { & $color '#E6CD98' } elseif ($nav.Tag -or $back) { $window.FindResource('Texte') } else { $grey }
        }
        $panel = if ($work) { 2 } else { $now }
        foreach ($i in 1..4) { $ui["Step$i"].Visibility = if ($i -eq $panel) { 'Visible' } else { 'Collapsed' } }
        $ui.Clouds.Visibility = if ($panel -le 2) { 'Visible' } else { 'Collapsed' }

        if ($panel -eq 1) {
            Set-Avatar 'Av1' $live
            $ui.Who1.Text = if ($live.Me) { "$($live.Name)$($live.Tag)" } else { '' }
            $ui.Title1.Text = if ($live.Defaults) { L 'def.title' $live.Name } elseif ($live.Me) { L 'one.title' $live.Name } else { T $live.Title }
            $ui.Text1.Text = if ($live.Defaults) { L 'def.text' } elseif ($live.Me) { L 'one.text' } else { T $live.Msg }
            $ui.BtnA.Visibility = if ($live.Me) { 'Visible' } else { 'Collapsed' }
            $ui.BtnA.IsEnabled = -not $busy
            $ui.BtnA.Content = L $(if ($busy) { 'st.copying' } elseif ($live.Defaults) { 'btn.copyanyway' } else { 'btn.copy' })
            $ui.Saves.Visibility = if (-not $busy -and $ui.Saves.Items.Count) { 'Visible' } else { 'Hidden' }
        }
        if ($panel -eq 2) {
            Set-Avatar 'Av2A' $source
            Set-Avatar 'Av2B' $(if ($work) { $live })
            # Une partie en cours ou un client qui charge : c'est ça qu'il faut dire, pas « connecte-toi ».
            $wait = -not $work -and -not $live.Me -and $live.Title -ne (M 'live.none')
            $ui.Title2.Text = if ($work) { T $work } elseif ($wait) { T $live.Title } else { L 'two.title' }
            $ui.Text2.Text = if ($work) { L 'work.text' } elseif ($wait) { T $live.Msg } elseif ($source.When) { L 'two.save' $source.Name $source.When } else { L 'two.text' $source.Name }
            $ui.BtnOther.Visibility = if ($work) { 'Hidden' } else { 'Visible' }
        }
        if ($panel -eq 3) {
            Set-Avatar 'Av3A' $source
            Set-Avatar 'Av3B' $live
            $chosen = Get-Chosen
            $total = 0; $possible = 0; $picked = 0
            foreach ($cat in $categories) {
                $n = (Get-Missing $cat $live).Count
                $stop = if ($source.Has[$cat] -eq $false) { 'val.missing' } elseif ($cat -eq 'runes' -and $live.Locked) { 'val.locked' }
                $boxes[$cat].IsEnabled = -not $stop
                if (-not $stop) { $possible++; $total += $n; if ($cat -in $chosen) { $picked++ } }
                $boxes[$cat].Content.Children[1].Text = if ($stop) { L $stop } elseif ($cat -notin $chosen) { L 'val.off' } elseif (-not $n) { L 'val.same' } elseif ($cat -in $lists) { L 'val.add' $n } else { L 'val.change' $n }
            }
            $ui.Text3.Text = L $(if ($total) { 'three.text' } else { 'three.same' }) $source.Name $live.Name
            $ui.BtnB.IsEnabled = $picked -gt 0
            $ui.BtnB.Content = L $(if (-not $picked) { 'btn.pick' } elseif ($picked -eq $possible) { 'btn.all' } else { 'btn.some' })
        }

        $where = "$now $panel $($panel -eq 1 -and $live.Me)"
        if ($where -ne $step) {
            $script:step = $where
            if ($now -ne 3) { $ui.Runes.Visibility = 'Collapsed' }
            Start-Motion $panel
            if ($ui.Help.Visibility -ne 'Visible') { $null = $(switch ($panel) { 1 { $ui.BtnA } 2 { $ui.BtnOther } 3 { $ui.BtnB } 4 { $ui.ReportScroll } }).Focus() }
        }
    }

    # L'écran arrive en fondu. À l'étape 2, le compte attendu respire, et le lien avance pendant le transfert.
    function Start-Motion($Panel) {
        if (-not $animate) { return }
        $double = [Windows.Media.Animation.DoubleAnimation]; $forever = [Windows.Media.Animation.RepeatBehavior]::Forever
        $ui["Step$Panel"].BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object $double -Property @{ From = 0; To = 1; Duration = [TimeSpan]::FromMilliseconds(220); FillBehavior = 'Stop' }))
        $ui.Link.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, [Windows.Media.Animation.AnimationTimeline]$(if ($work) { New-Object $double -Property @{ From = 0; To = -3.3; Duration = [TimeSpan]::FromMilliseconds(380); RepeatBehavior = $forever } }))
        $breath = New-Object Windows.Media.ScaleTransform 1, 1
        $ui.Av2B.RenderTransform = $breath
        if ($Panel -eq 2 -and -not $work) {
            foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
                $breath.BeginAnimation($p, (New-Object $double -Property @{ From = 1; To = 1.06; Duration = [TimeSpan]::FromMilliseconds(1400); AutoReverse = $true; RepeatBehavior = $forever; EasingFunction = New-Object Windows.Media.Animation.SineEase }))
            }
        }
    }

    function Update-Saves {
        $ui.Saves.Items.Clear()
        foreach ($d in Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending) {
            if ($d.Name -notmatch '^(\d{4}-\d\d-\d\d) (\d\d)-(\d\d)-\d\d (.+) (source|before transfer|avant transfert)$') { continue }
            $when = "$($Matches[1]) $($Matches[2]):$($Matches[3])"; $name = $Matches[4]
            $null = $ui.Saves.Items.Add((New-Object Windows.Controls.ComboBoxItem -Property @{
                Content = $(if ($Matches[5] -eq 'source') { "$name, $when" } else { L 'save.before' $name $when })
                Tag = @{ Dir = $d.FullName; Name = $name; When = $when }
            }))
        }
    }

    function Send-Command($Command, $Title) {
        $script:busy = $true
        $script:work = $Title
        $script:reading = $false
        $sync.Command = $Command
        Update-View
    }

    # ---------- rapport ----------
    function Add-Card($Title, $Items, $Hint, $Bad) {
        $text = if ($Bad) { & $color '#FFDCCF' } else { $window.FindResource('Texte') }
        $body = New-Object Windows.Controls.StackPanel
        $head = New-Text $Title 18 $text $true
        $head.Margin = '0,0,0,8'
        $null = $body.Children.Add($head)
        if ($Hint -and -not $Bad) { $h = New-Text $Hint 13 $grey; $h.Margin = '0,-3,0,8'; $null = $body.Children.Add($h) }
        foreach ($item in $Items) {
            $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,4,0,4' }
            if ($item -is [array]) {
                $value = New-Text $item[1] 14 $text; $value.Margin = '14,0,0,0'
                [Windows.Controls.DockPanel]::SetDock($value, 'Right')
                $null = $row.Children.Add($value)
                $null = $row.Children.Add((New-Text $item[0] 14 $text $true))
            } else {
                $null = $row.Children.Add((New-Object Windows.Shapes.Ellipse -Property @{ Width = 7; Height = 7; Fill = $(if ($Bad) { & $color '#FF9D80' } else { $gold }); Margin = '0,7,12,0'; VerticalAlignment = 'Top' }))
                $null = $row.Children.Add((New-Text $item 14 $text))
            }
            $null = $body.Children.Add($row)
        }
        if ($Hint -and $Bad) { $h = New-Text $Hint 13 (& $color '#FFC9B7'); $h.Margin = '0,8,0,0'; $null = $body.Children.Add($h) }
        $null = $ui.ReportCards.Children.Add((New-Object Windows.Controls.Border -Property @{ Child = $body; CornerRadius = 28; Padding = '26,20,26,20'; Background = $(if ($Bad) { & $color '#4D272B' } else { $card }); Margin = $(if ($ui.ReportCards.Children.Count) { '0,16,0,0' } else { '0' }) }))
    }

    # Une ligne à gauche : coche si quelque chose est en place, tiret si la catégorie n'a pas été copiée.
    function Add-Good($Name, $Value, $Done) {
        $row = New-Object Windows.Controls.DockPanel
        $mark = New-Object Windows.Controls.Grid -Property @{ Width = 22; Height = 22; Margin = '0,0,12,0'; VerticalAlignment = 'Center' }
        $null = $mark.Children.Add((New-Object Windows.Shapes.Ellipse -Property @{ Fill = & $color $(if ($Done) { '#0F4353' } else { '#24385C' }) }))
        $null = $mark.Children.Add((New-Object Windows.Shapes.Path -Property @{ Data = [Windows.Media.Geometry]::Parse($(if ($Done) { 'M6.5,11.3 L9.6,14.4 L15.6,8' } else { 'M7,11 L15,11' })); Stroke = $(if ($Done) { & $color '#7FEAE0' } else { $grey }); StrokeThickness = 2.2; StrokeStartLineCap = 'Round'; StrokeEndLineCap = 'Round'; StrokeLineJoin = 'Round' }))
        $right = New-Text $Value 14 $grey
        $right.VerticalAlignment = 'Center'; $right.Margin = '12,0,0,0'
        [Windows.Controls.DockPanel]::SetDock($right, 'Right')
        $left = New-Text $Name 15 $(if (-not $Done) { $grey }) $true
        $left.VerticalAlignment = 'Center'
        foreach ($part in $mark, $right, $left) { $null = $row.Children.Add($part) }
        $null = $ui.GoodList.Children.Add($row)
    }

    # Un réglage raté devient « Mini-carte : Taille » et « 1 au lieu de 0.3 ». Les noms techniques restent quand il n'y en a pas de plus simple.
    function Format-Problem($Coded) {
        $parts = $Coded.Split([char]31)
        if ($parts[0] -ne (M 'bad.value')) { $text = T $Coded; return $text.Substring(0, 1).ToUpper() + $text.Substring(1) }
        $name = ($parts[2] -split '\.')[-1]
        if ($strings["name.$name"]) { $name = L "name.$name" }
        , @((L 'err.step' (T $parts[1]) $name), (L 'bad.found' (T $parts[3]) (T $parts[4])))
    }

    function Show-Report($R) {
        $script:lastReport = $R
        $script:reading = $true
        $total = Get-Total $R 'Total'
        Set-Avatar 'Av4' $R.Who
        $ui.Ring.Stroke = if ($R.Level -eq 'erreur') { & $color '#FF9D80' } else { $teal }
        $ui.RingBad.Visibility = if ($R.Level -eq 'attention') { 'Visible' } else { 'Collapsed' }
        $ui.ReportTitle.Text = Get-Title $R
        $ui.ReportSummary.Text = if ($R.Checked -and -not $R.Undo -and $total) { L 'rep.count' (Get-Total $R 'Ok') $total $R.To } else { Get-Summary $R }
        $ui.BtnReportCopy.Content = L 'rep.copy'

        $ui.GoodList.Children.Clear()
        foreach ($cat in $categories) {
            $row = @($R.Rows | Where-Object { $_.Cat -eq $cat })[0]
            $skip = @($R.Skipped | Where-Object { $_.Split([char]31)[1] -eq (M "cat.$cat") -and $_ -notlike "$(M 'item.named')*" })[0]
            if ($row) { Add-Good (L "cat.$cat") $(if ($row.Ok -eq $row.Total -and -not $row.Changed) { L 'val.same' } else { L 'row.of' $row.Ok $row.Total }) ([bool]$row.Ok) }
            elseif ($skip) { Add-Good (L "cat.$cat") (L (@{ (M 'skip.locked') = 'val.locked'; (M 'skip.missing') = 'val.missing'; (M 'skip.off') = 'val.off' }[$skip.Split([char]31)[0]])) $false }
        }
        $ui.ReportCards.Children.Clear()
        $problems = @(Get-Problems $R)
        if ($problems) {
            $items = @(foreach ($p in $problems | Select-Object -First 25) { , (Format-Problem $p) })
            if ($problems.Count -gt 25) { $items += L 'rep.more' ($problems.Count - 25) }
            Add-Card (L 'rep.bad') $items $(if ($R.Bad) { L 'bad.hint' }) $true
        }
        $pages = @($R.Skipped | Where-Object { $_ -like "$(M 'item.named')*" } | ForEach-Object { T $_ })
        if ($pages) { Add-Card (L 'rep.skipped') $pages }
        if ($R.Removed) { Add-Card (L 'rep.removed') @($R.Removed | ForEach-Object { T $_ }) }
        if ($R.Started -and -not $R.Undo) { Add-Card (L 'rep.self') @(Get-Manual | ForEach-Object { $_.Substring(0, 1).ToUpper() + $_.Substring(1) }) (L 'rep.selfhint') }

        # S'il n'y a rien d'un côté, l'autre prend toute la largeur.
        $hasGood = $ui.GoodList.Children.Count -and $R.Checked; $hasCards = $ui.ReportCards.Children.Count
        $ui.GoodCard.Visibility = if ($hasGood) { 'Visible' } else { 'Collapsed' }
        $ui.ReportScroll.Visibility = if ($hasCards) { 'Visible' } else { 'Collapsed' }
        $ui.GoodCard.Margin = if ($hasCards) { '0,0,10,0' } else { '0' }
        $ui.ReportScroll.Margin = if ($hasGood) { '10,0,0,0' } else { '0' }
        [Windows.Controls.Grid]::SetColumnSpan($ui.GoodCard, $(if ($hasCards) { 1 } else { 2 }))
        [Windows.Controls.Grid]::SetColumn($ui.ReportScroll, $(if ($hasGood) { 1 } else { 0 }))
        [Windows.Controls.Grid]::SetColumnSpan($ui.ReportScroll, $(if ($hasGood) { 1 } else { 2 }))
        $ui.BtnUndo.Visibility = if ($R.CanUndo) { 'Visible' } else { 'Collapsed' }
        $ui.BtnUndo.Content = L 'rep.undo'
        $ui.BtnFinish.Content = L 'btn.finish'
        $ui.BtnRetry.Content = L 'btn.retry'
        $ui.BtnRetry.Visibility = if ($R.Kind -eq 'ok') { 'Collapsed' } else { 'Visible' }
        $ui.ReportCards.Margin = '0'
        $ui.ReportScroll.ScrollToTop()
    }

    # La barre de défilement ne doit pas coller aux cartes.
    $ui.ReportScroll.Add_ScrollChanged({ if ($ui.ReportScroll.ScrollableHeight -gt 0) { $ui.ReportCards.Margin = '0,0,14,0' } })
    $ui.BtnReportCopy.Add_Click({
        # Le presse-papiers peut être occupé un instant par une autre application.
        for ($i = 0; $i -lt 5; $i++) {
            try { [Windows.Clipboard]::SetDataObject((Format-Report $lastReport), $true); $ui.BtnReportCopy.Content = L 'rep.copied'; return }
            catch { Start-Sleep -Milliseconds 80 }
        }
        $ui.BtnReportCopy.Content = L 'rep.copyfail'
    })
    $ui.BtnFinish.Add_Click({ $window.Close() })
    $ui.BtnRetry.Add_Click({
        $script:reading = $false
        Update-View
    })
    $ui.BtnUndo.Add_Click({
        $live = $sync.Live
        if ($live.Me.puuid -ne $lastReport.Me.puuid) { $ui.BtnUndo.Content = L 'rep.reconnect'; return }
        Send-Command @{ Do = 'appliquer'; Undo = $true; Me = $live.Me; Icon = $live.Icon; Dir = $lastReport.BackupDir; From = M 'from.undo'
            Cats = $lastReport.Cats; Runes = $null; DropRunes = $lastReport.NewRunes; DropSets = $lastReport.NewSets } (M 'work.undo' $live.Name)
    })

    # ---------- mise à jour ----------
    # $update : '' (proposée), 'loading' (téléchargement) ou le message d'erreur.
    $update = ''
    $updateSeen = $false
    function Update-Update {
        if (-not ($new = $sync.Update)) { return }
        $loading = $update -eq 'loading'; $failed = $update -and -not $loading
        $ui.BtnUpdate.Content = L 'upd.pill' $new.Version
        $ui.BtnUpdate.Visibility = 'Visible'
        $ui.UpdateTitle.Text = if ($failed) { L 'upd.failtitle' } else { L 'upd.title' $new.Version }
        $ui.UpdateText.Text = if ($failed) { L 'upd.fail' $update } else { L 'upd.text' $appVersion }
        $ui.BtnUpdateNews.Content = L 'upd.news'
        $ui.BtnUpdateNews.Visibility = if ($failed) { 'Collapsed' } else { 'Visible' }
        $ui.BtnUpdateGo.Content = L $(if ($failed) { 'upd.page' } elseif ($loading) { 'upd.loading' } else { 'upd.go' })
        $ui.BtnUpdateGo.IsEnabled = -not $loading
        $ui.BtnUpdateLater.Content = L 'upd.later'
        $ui.BtnUpdateLater.Visibility = if ($loading) { 'Collapsed' } else { 'Visible' }
    }
    function Show-Update($Open) {
        if ($Open) { Update-Update }
        $ui.Update.Visibility = if ($Open) { 'Visible' } else { 'Collapsed' }
        $null = $(if ($Open) { $ui.BtnUpdateGo } else { $ui.BtnUpdate }).Focus()
    }
    $ui.BtnUpdate.Add_Click({ if ($busy) { Show-Toast (M 'st.busy') } else { Show-Update $true } })
    $ui.BtnUpdateLater.Add_Click({ $script:update = ''; Show-Update $false })
    $ui.BtnUpdateNews.Add_Click({ Start-Process $sync.Update.Page })
    $ui.BtnUpdateGo.Add_Click({
        if ($update) { Start-Process $sync.Update.Page; return }
        $script:update = 'loading'
        Update-Update
        Start-Background 'try { $sync.UpdateFile = Save-Update $sync.Update $env:SELF } catch { $sync.UpdateError = $_.Exception.Message }'
    })
    $ui.HelpUpdates.IsChecked = $updates
    $ui.HelpUpdates.Add_Click({ $script:updates = [bool]$ui.HelpUpdates.IsChecked; Save-Choices })

    function Watch-Update {
        # Proposée d'office au lancement seulement : après, la pastille en haut suffit.
        if ($sync.Update -and -not $updateSeen) {
            $script:updateSeen = $true
            Update-Update
            if (-not ($busy -or $source -or $reading) -and $ui.Help.Visibility -ne 'Visible') { Show-Update $true }
        }
        if ($sync.UpdateFile) {
            $file = $sync.UpdateFile; $sync.UpdateFile = $null
            try { Install-Update $file $env:SELF } catch { $sync.UpdateError = $_.Exception.Message; return }
            try { Start-Process -FilePath $env:SELF; $window.Close() }
            catch { $ui.BtnUpdate.Visibility = 'Collapsed'; $ui.Update.Visibility = 'Collapsed'; Show-Toast (M 'upd.reopen') }
        }
        if ($sync.UpdateError) { $script:update = T $sync.UpdateError; $sync.UpdateError = $null; Update-Update }
    }

    # ---------- étapes ----------
    function Reset-Source {
        if ($busy) { return }
        $script:source = $null
        $script:reading = $false
        $ui.Saves.SelectedIndex = -1
        Update-View
    }
    $ui.BtnOther.Add_Click({ Reset-Source })
    $ui.BtnOther3.Add_Click({ Reset-Source })
    $ui.Nav1.Add_Click({ if ($ui.Nav1.Focusable) { Reset-Source } })
    $ui.Nav3.Add_Click({ if ($ui.Nav3.Focusable) { $script:reading = $false; Update-View } })
    $ui.Nav4.Add_Click({ if ($ui.Nav4.Focusable) { Show-Report $lastReport; Update-View } })
    $ui.BtnA.Add_Click({
        if ($sync.Live.Me -and -not $busy) { Send-Command @{ Do = 'copier'; Me = $sync.Live.Me; Icon = $sync.Live.Icon } $null }
    })
    $ui.Saves.Add_SelectionChanged({
        if (-not $ui.Saves.SelectedItem) { return }
        $tag = $ui.Saves.SelectedItem.Tag
        try {
            $s = Read-Source $tag.Dir $tag.Name '' ''
            $s.When = $tag.When
            $script:source = $s
        } catch { Show-Toast (M 'st.badsave' $_.Exception.Message) }
        Update-View
    })

    function Show-Help($Open) {
        if ($update -eq 'loading') { return }
        $ui.Runes.Visibility = 'Collapsed'; $ui.Update.Visibility = 'Collapsed'
        $ui.Help.Visibility = if ($Open) { 'Visible' } else { 'Collapsed' }
        $null = $(if ($Open) { $ui.BtnHelpClose } else { $ui.BtnHelp }).Focus()
    }
    $ui.BtnHelp.Add_Click({ Show-Help ($ui.Help.Visibility -ne 'Visible') })
    $ui.BtnHelpClose.Add_Click({ Show-Help $false })
    $window.Add_PreviewKeyDown({
        if ($_.Key -ne 'Escape') { return }
        if ($ui.Update.Visibility -eq 'Visible') { if ($update -ne 'loading') { $script:update = ''; Show-Update $false }; $_.Handled = $true; return }
        if ($ui.Help.Visibility -eq 'Visible') { Show-Help $false; $_.Handled = $true }
        elseif ($ui.Runes.Visibility -eq 'Visible') { $ui.Runes.Visibility = 'Collapsed'; $_.Handled = $true }
    })
    $ui.BtnFolder.Add_Click({
        try {
            $null = New-Item -ItemType Directory -Force -Path $backupRoot
            Start-Process explorer.exe "`"$backupRoot`""
        } catch { Show-Toast (M 'st.folder' $_.Exception.Message) }
    })
    $ui.BtnMin.Add_Click({ $window.WindowState = 'Minimized' })
    $ui.BtnClose.Add_Click({ $window.Close() })

    # $Runes : les pages choisies, ou $null pour toutes.
    function Start-Transfer($Runes, $Clear) {
        $live = $sync.Live
        $cats = Get-Chosen
        if ($live.Locked) { $cats = @($cats | Where-Object { $_ -ne 'runes' }) }
        $from = if ($source.Puuid) { "$($source.Name)$($source.Tag)" } else { M 'from.save' $source.Name $source.When }
        Send-Command @{ Do = 'appliquer'; Me = $live.Me; Icon = $live.Icon; Dir = $source.Dir; From = $from; Cats = $cats; Runes = $Runes; ClearRunes = $Clear; Locked = $live.Locked } (M 'work.copy' $live.Name)
    }

    # Combien de nouvelles pages peuvent entrer, avec ou sans ménage.
    function Get-RuneLimit {
        if (-not $ui.RunesClear.IsChecked) { return $sync.Live.Room }
        $common = @($source.Flat.Keys -like 'runes|*').Count - $ui.RunesList.Children.Count
        [Math]::Max(0, $sync.Live.Slots - $common)
    }

    function Update-Runes {
        $limit = Get-RuneLimit
        $n = @($ui.RunesList.Children | Where-Object { $_.IsChecked }).Count
        $fits = $n -le $limit
        $ui.BtnRunesGo.IsEnabled = $fits
        $ui.BtnRunesGo.Content = if (-not $fits) { L 'runes.toomany' $n $limit } elseif ($n) { L 'runes.go' $n } else { L 'runes.none' }
    }

    function Show-Runes($Missing) {
        $live = $sync.Live
        $mine = @($live.Flat.Keys -like 'runes|*' | Where-Object { -not $source.Flat.ContainsKey($_) }).Count
        $ui.RunesText.Text = L 'runes.text' $Missing.Count $live.Room $live.Slots
        $ui.RunesClear.IsChecked = $false
        $ui.RunesClear.Content = New-Text (L 'runes.clear' $mine) 14
        $ui.RunesClear.Visibility = if ($mine) { 'Visible' } else { 'Collapsed' }
        $ui.RunesList.Children.Clear()
        foreach ($key in $Missing | Sort-Object) {
            $box = New-Object Windows.Controls.CheckBox -Property @{ Content = New-Text $source.Flat[$key] 15; Tag = ($key -split '\|', 2)[1]; Margin = '0,6,0,6'; IsChecked = $ui.RunesList.Children.Count -lt $live.Room }
            $box.Add_Click({ Update-Runes })
            $null = $ui.RunesList.Children.Add($box)
        }
        Update-Runes
        $ui.Runes.Visibility = 'Visible'
        $null = $ui.BtnRunesCancel.Focus()
    }

    $ui.BtnB.Add_Click({
        $live = $sync.Live
        if ($busy -or -not (Test-Ready)) { return }
        $missing = if ('runes' -in (Get-Chosen) -and -not $live.Locked) { Get-Missing 'runes' $live }
        if ($null -ne $live.Room -and @($missing).Count -gt $live.Room) { Show-Runes @($missing) } else { Start-Transfer $null $false }
    })
    $ui.RunesClear.Add_Click({ Update-Runes })
    $ui.BtnRunesCancel.Add_Click({ $ui.Runes.Visibility = 'Collapsed' })
    $ui.BtnRunesGo.Add_Click({
        $ui.Runes.Visibility = 'Collapsed'
        if ($busy -or -not (Test-Ready)) { return }
        # Celles que le compte B a déjà restent demandées, sinon le ménage les supprimerait.
        $picked = @($ui.RunesList.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
        $listed = @($ui.RunesList.Children | ForEach-Object { $_.Tag })
        $common = @($source.Flat.Keys -like 'runes|*' | ForEach-Object { ($_ -split '\|', 2)[1] } | Where-Object { $_ -notin $listed })
        # Sans aucune page choisie, on ne supprime rien.
        Start-Transfer @($picked + $common) ([bool]($ui.RunesClear.IsChecked -and $picked))
    })

    $timer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(200) }
    $timer.Add_Tick({
        if ($toastEnd -and (Get-Date) -gt $toastEnd) { $ui.Toast.Visibility = 'Collapsed'; $script:toastEnd = $null }
        if ($r = $sync.Result) {
            $sync.Result = $null
            $script:busy = $false
            $script:work = $null
            Update-Saves
            if ($r.Source) { $script:source = $r.Source } else { Show-Report $r.Report }
        }
        Watch-Update
        Update-View
    })
    # Fermer pendant l'écriture laisserait le compte B à moitié réglé.
    $window.Add_Closing({ if ($busy) { $_.Cancel = $true; Show-Toast (M 'st.busy') } })

    function Start-Background($Code) {
        $runspace = [RunspaceFactory]::CreateRunspace()
        $runspace.Open()
        $runspace.SessionStateProxy.SetVariable('sync', $sync)
        $job = [PowerShell]::Create()
        $job.Runspace = $runspace
        $null = $job.AddScript("$engine`n$Code").BeginInvoke()
    }
    Start-Background $worker
    # Sans internet ou sans réponse de GitHub, l'outil marche pareil. Le .cmd des tests ne se met pas à jour.
    if ($updates -and $env:SELF -like '*.exe') { Start-Background 'try { $sync.Update = Find-Update } catch { }' }

    Update-Texts
    $ui.Language.SelectedIndex = @($languages.Keys).IndexOf($lang)
    $ui.Language.Add_SelectionChanged({ $script:lang = $ui.Language.SelectedItem.Tag; Update-Texts; Save-Choices })
    $timer.Start()
    $null = $window.ShowDialog()
    $sync.Stop = $true
} catch { [Windows.MessageBox]::Show((L 'x.start' $_.Exception.Message), 'LoL - Settings Transfer', 'OK', 'Error') | Out-Null }
