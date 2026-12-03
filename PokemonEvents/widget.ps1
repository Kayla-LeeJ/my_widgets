# Pokemon Events desktop widget
# Shows current and upcoming events from events.json (kept up to date by a daily Claude task, see update-task.md).
# Each game you pick gets a column with its official logo and artwork (art\brand).
# Drag to move. Right-click for options (pick games and event types there). Click a code to copy it.
# Start it with:  powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File .\widget.ps1

# PSScriptAnalyzer rules that don't fit a desktop widget: its Update-/Set- functions redraw the window
# (no -WhatIf to offer), WPF event handlers get (sender, args) whether they use them or not, a failed
# picture download or settings save should never stop the widget, and names like Find-WidgetHideButtons read better plural.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingEmptyCatchBlock', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '')]
param()

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Here       = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:EventsPath = Join-Path $script:Here 'events.json'
$script:StatePath  = Join-Path $script:Here 'state.json'
$script:NewForDays = 3
$script:Inv        = [Globalization.CultureInfo]::InvariantCulture

# Only one copy at a time
$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\PokemonEventsWidget', [ref]$createdNew)
if (-not $createdNew) { exit }

# ---------- look of each game ----------
$script:Themes = @{
    'pokopia' = @{
        Night = $false; SkyTop = '#FFBFE4FF'; SkyBottom = '#FFEFF9DD'
        TitleInk = '#FF2D6B2E'; TitleFont = 'Segoe Print'; BodyFont = 'Segoe UI'; NumFont = 'Segoe UI Black'
        Ink = '#FF24311E'; Muted = '#FF5F6E55'; Accent = '#FF3C9A44'; Soon = '#FFE0782F'; Up = '#FF2F7FC1'
        Card = '#FFFFFDF4'; CardUp = '#C8FFFDF4'; CardEdge = '#FFC5DEB0'; Track = '#FFE1EAD0'; Tag = '#FFE0F0CF'
    }
    'legends-za' = @{
        Night = $true; SkyTop = '#FF55308F'; SkyBottom = '#FF130C31'
        TitleInk = '#FFFFE45C'; TitleFont = 'Bahnschrift'; BodyFont = 'Segoe UI'; NumFont = 'Bahnschrift'
        Ink = '#FFFFFFFF'; Muted = '#FFB0A8DA'; Accent = '#FFFFE45C'; Soon = '#FFFF8A3D'; Up = '#FFFF5FB0'
        Track = '#2EFFFFFF'; Tag = '#2EFFFFFF'
    }
}
# Official logos and backgrounds (from pokopia.pokemon.com and legends.pokemon.com), with a tint so the cards stay readable.
$script:Themes['pokopia'].Logo = 'brand\pokopia-logo.png'
$script:Themes['pokopia'].Bg   = 'brand\pokopia-bg.jpg'
$script:Themes['pokopia'].Tint = @(@('#00FFFFFF', 0.0), @('#14F7FBEC', 0.16), @('#4DF7FBEC', 0.5), @('#73F7FBEC', 1.0))
$script:Themes['pokopia'].CardUp = '#F0FFFDF4'   # cards sit on the full-colour town now, so keep them solid
$script:Themes['legends-za'].Muted = '#FFD3CCF0' # brighter small text on the night side
$script:Themes['legends-za'].Logo = 'brand\za-logo.png'
$script:Themes['legends-za'].Bg   = 'brand\za-bg.jpg'
$script:Themes['legends-za'].Tint = @(@('#80241048', 0.0), @('#CC1C1145', 0.25), @('#F2130C31', 1.0))
# colours that used to be fixed in the drawing code (kept the same for these two games)
$script:Themes['pokopia'].Circle = '#FFE2F1D0'; $script:Themes['pokopia'].Shadow = '#FF6F8F5A'
$script:Themes['legends-za'].CardBg = '#5C1A1042'; $script:Themes['legends-za'].Raised = '#FF3A2A70'; $script:Themes['legends-za'].Skyline = $true

# ---------- state (position, always-on-top, first-seen times for "New" badges) ----------
$script:State = @{ Left = $null; Top = $null; Width = $null; Height = $null; UserHeight = $null; Topmost = $false; Seen = @{}; Art = @{}; Hidden = @{} }
if (Test-Path $script:StatePath) {
    try {
        $raw = Get-Content $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:State.Left    = $raw.Left
        $script:State.Top     = $raw.Top
        $script:State.Topmost = [bool]$raw.Topmost
        if ($raw.Width)  { $script:State.Width  = [double]$raw.Width }
        if ($raw.Height) { $script:State.Height = [double]$raw.Height }
        if ($raw.UserHeight) { $script:State.UserHeight = [double]$raw.UserHeight }
        if ($raw.Seen) { foreach ($p in $raw.Seen.PSObject.Properties) { $script:State.Seen[$p.Name] = [string]$p.Value } }
        if ($raw.Art)  { foreach ($p in $raw.Art.PSObject.Properties)  { $script:State.Art[$p.Name]  = [string]$p.Value } }
        if ($raw.Hidden) { foreach ($p in $raw.Hidden.PSObject.Properties) { $script:State.Hidden[$p.Name] = [string]$p.Value } }
    } catch { }
}

function Save-WidgetState {
    try {
        [pscustomobject]@{
            Left    = $script:State.Left
            Top     = $script:State.Top
            Topmost = $script:State.Topmost
            Width   = $script:State.Width
            Height  = $script:State.Height
            UserHeight = $script:State.UserHeight
            Seen   = [pscustomobject]$script:State.Seen
            Art     = [pscustomobject]$script:State.Art
            Hidden  = [pscustomobject]$script:State.Hidden
        } | ConvertTo-Json -Depth 4 | Set-Content -Path $script:StatePath -Encoding UTF8
    } catch { }
}

# ---------- settings (which games and event types you chose in the setup window) ----------
# Events come from the shared feed (feed\events.json in the my_widgets repo, refreshed daily by a GitHub Action)
# unless "feed" is false, e.g. when you run your own Claude task that writes events.json here.
# settings.json only decides what you see: the feed always holds every game.
$script:SettingsPath = Join-Path $script:Here 'settings.json'
$script:DefaultFeedUrl = 'https://raw.githubusercontent.com/Kayla-LeeJ/My_widgets/main/PokemonEvents/feed/events.json'
$script:Settings = @{ Games = @('pokopia', 'legends-za'); HiddenKinds = @(); Feed = $true; FeedUrl = $script:DefaultFeedUrl }
$script:NeedsSetup = -not (Test-Path $script:SettingsPath)
if (-not $script:NeedsSetup) {
    try {
        $raw = Get-Content $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw.games) { $script:Settings.Games = @($raw.games | ForEach-Object { [string]$_ }) }
        if ($raw.hiddenKinds) { $script:Settings.HiddenKinds = @($raw.hiddenKinds | ForEach-Object { [string]$_ }) }
        if ($null -ne $raw.feed) { $script:Settings.Feed = [bool]$raw.feed }
        if ($raw.feedUrl) { $script:Settings.FeedUrl = [string]$raw.feedUrl }
    } catch { $script:NeedsSetup = $true }
}

function Save-WidgetSettings {
    try {
        [pscustomobject]@{
            note        = 'Chosen in the widget (right-click > Choose games). feed: false = use your own events.json instead of the shared list.'
            games       = @($script:Settings.Games)
            hiddenKinds = @($script:Settings.HiddenKinds)
            feed        = [bool]$script:Settings.Feed
            feedUrl     = [string]$script:Settings.FeedUrl
        } | ConvertTo-Json -Depth 3 | Set-Content -Path $script:SettingsPath -Encoding UTF8
    } catch { }
}

# ---------- small helpers ----------
function ConvertTo-WidgetColor([string]$hex) { return [System.Windows.Media.ColorConverter]::ConvertFromString($hex) }
function New-Brush([string]$hex) { return New-Object System.Windows.Media.SolidColorBrush (ConvertTo-WidgetColor $hex) }
function New-Thick {
    # accepts "New-Thick 1, 2, 3, 4" (one array) or "New-Thick 1 2 3 4"
    $v = @($args | ForEach-Object { $_ } | ForEach-Object { [double]$_ })
    return New-Object System.Windows.Thickness -ArgumentList $v[0], $v[1], $v[2], $v[3]
}
function New-Radius($r) { return New-Object System.Windows.CornerRadius $r }

function New-Glow([string]$hex, [double]$blur = 10, [double]$opacity = 0.85) {
    $g = New-Object System.Windows.Media.Effects.DropShadowEffect
    $g.Color = ConvertTo-WidgetColor $hex; $g.BlurRadius = $blur; $g.ShadowDepth = 0; $g.Opacity = $opacity
    return $g
}

function ConvertTo-WidgetDate($value) {
    if ($null -eq $value -or [string]$value -eq '') { return $null }
    return [DateTimeOffset]::Parse([string]$value, $script:Inv)
}

function Format-WidgetSpan([TimeSpan]$span) {
    if ($span.TotalDays -ge 2)  { return ('{0} days' -f [math]::Floor($span.TotalDays)) }
    if ($span.TotalDays -ge 1)  { return ('1 day {0}h' -f $span.Hours) }
    if ($span.TotalHours -ge 1) { return ('{0}h {1}m' -f [math]::Floor($span.TotalHours), $span.Minutes) }
    return ('{0}m' -f [math]::Max(1, [math]::Floor($span.TotalMinutes)))
}

function New-Txt([string]$text, [double]$size, [string]$color, [string]$weight = 'Normal', [string]$font = 'Segoe UI') {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $text
    $tb.FontSize = $size
    $tb.Foreground = New-Brush $color
    $tb.FontWeight = [System.Windows.FontWeights]::$weight
    $tb.FontFamily = New-Object System.Windows.Media.FontFamily $font
    $tb.TextWrapping = 'Wrap'
    return $tb
}

# blend colour a toward colour b (t = 0..1), returns #AARRGGBB
function Join-WidgetColor([string]$a, [string]$b, [double]$t, [int]$alpha = 255) {
    $ca = ConvertTo-WidgetColor $a; $cb = ConvertTo-WidgetColor $b
    $mix = { param($x, $y) [int][math]::Round($x + ($y - $x) * $t) }
    return ('#{0:X2}{1:X2}{2:X2}{3:X2}' -f $alpha, (& $mix $ca.R $cb.R), (& $mix $ca.G $cb.G), (& $mix $ca.B $cb.B))
}

# a full theme from a few colours: a day look (light sky, cream cards) or a night look (dark sky, glowing text)
function New-WidgetTheme($g) {
    $acc = $g.Accent
    if ($g.Night) {
        return @{
            Night = $true; SkyTop = $g.Top; SkyBottom = $g.Bottom
            TitleInk = $acc; TitleFont = 'Bahnschrift'; BodyFont = 'Segoe UI'; NumFont = 'Bahnschrift'
            Ink = '#FFFFFFFF'; Muted = (Join-WidgetColor $g.Top '#FFFFFFFF' 0.78); Accent = $acc; Soon = '#FFFF8A3D'
            Up = $(if ($g.Up) { $g.Up } else { '#FFFF7FC8' })
            Track = '#2EFFFFFF'; Tag = '#2EFFFFFF'
            CardBg = (Join-WidgetColor $g.Bottom $g.Top 0.35 0x8C); Raised = (Join-WidgetColor $g.Top '#FFFFFFFF' 0.15)
        }
    }
    return @{
        Night = $false; SkyTop = $g.Top; SkyBottom = $g.Bottom
        TitleInk = (Join-WidgetColor $acc '#FF000000' 0.42); TitleFont = 'Segoe UI'; BodyFont = 'Segoe UI'; NumFont = 'Segoe UI Black'
        Ink = '#FF23262D'; Muted = '#FF5D6370'; Accent = $acc; Soon = '#FFE0782F'
        Up = $(if ($g.Up) { $g.Up } else { '#FF2F7FC1' })
        Card = '#FFFFFEFA'; CardUp = '#E6FFFEFA'; CardEdge = (Join-WidgetColor $acc '#FFFFFFFF' 0.6)
        Track = (Join-WidgetColor $acc '#FFFFFFFF' 0.82); Tag = (Join-WidgetColor $acc '#FFFFFFFF' 0.85)
        Circle = (Join-WidgetColor $acc '#FFFFFFFF' 0.8); Shadow = (Join-WidgetColor $acc '#FF000000' 0.4)
    }
}

# ---------- every game you can pick in the setup window ----------
# Group decides where it sits in the setup window. Tracks is the short "what you'll see" line.
# The daily Claude task has the matching list of sources for each id (keep the ids in sync).
$P = "Pok$([char]0xE9)mon"
$script:Catalog = @(
    @{ Id = 'pokopia';        Name = "$P Pokopia";               Group = 'Switch'; Accent = '#FF3C9A44'; Tracks = 'Events, Mystery Gifts, Expansion Pass' }
    @{ Id = 'legends-za';     Name = "$P Legends: Z-A";          Group = 'Switch'; Accent = '#FFE6B800'; Tracks = 'Mystery Gifts, codes, Ranked seasons' }
    @{ Id = 'scarlet-violet'; Name = "$P Scarlet & Violet";      Group = 'Switch'; Accent = '#FFFF7A5C'; Top = '#FF4A1D3F'; Bottom = '#FF170A1E'; Night = $true; Up = '#FFC39BFF'; Tracks = 'Tera Raid events, Mystery Gifts, Ranked' }
    @{ Id = 'champions';      Name = "$P Champions";             Group = 'Switch'; Accent = '#FF4FD3FF'; Top = '#FF1F3E91'; Bottom = '#FF0A1236'; Night = $true; Tracks = 'Ranked seasons, events, tournaments' }
    @{ Id = 'home';           Name = "$P HOME";                  Group = 'Switch'; Accent = '#FF1F9E8F'; Top = '#FFC9F1EA'; Bottom = '#FFF3FBF9'; Tracks = "Gift $P, updates" }
    @{ Id = 'unite';          Name = "$P UNITE";                 Group = 'Switch'; Accent = '#FFFFB020'; Top = '#FF114E6E'; Bottom = '#FF061C2B'; Night = $true; Up = '#FF6FE3FF'; Tracks = "Events, new $P, ranked seasons" }
    @{ Id = 'go';             Name = "$P GO";                    Group = 'Phone';  Accent = '#FF1F8FD1'; Top = '#FFBFE7FF'; Bottom = '#FFE5F6E0'; Up = '#FF8A4FD0'; Tracks = 'Community Days, raids, Spotlight Hours, events' }
    @{ Id = 'tcg-pocket';     Name = "$P TCG Pocket";            Group = 'Phone';  Accent = '#FFFFD54A'; Top = '#FF2C3B6A'; Bottom = '#FF0E1426'; Night = $true; Tracks = 'New packs, events, missions' }
    @{ Id = 'sleep';          Name = "$P Sleep";                 Group = 'Phone';  Accent = '#FF9CC2FF'; Top = '#FF2A3270'; Bottom = '#FF0B0E2A'; Night = $true; Up = '#FFFFC26F'; Tracks = 'Good Sleep Days, research events' }
    @{ Id = 'masters';        Name = "$P Masters EX";            Group = 'Phone';  Accent = '#FFC93C7E'; Top = '#FFFFD9EA'; Bottom = '#FFFFF5F9'; Tracks = 'Events, new sync pairs' }
    @{ Id = 'championships';  Name = 'World Championships & Play!'; Group = 'World'; Accent = '#FFFFC94A'; Top = '#FF143A6C'; Bottom = '#FF06142A'; Night = $true; Tracks = 'Worlds, Internationals, regional events' }
    @{ Id = 'tcg';            Name = "$P Trading Card Game";     Group = 'World';  Accent = '#FFC27C00'; Top = '#FFFFEFB5'; Bottom = '#FFFFFBEA'; BusyArt = $true; Tracks = 'New card sets, prereleases' }
)
$script:CatalogById = @{}
foreach ($c in $script:Catalog) {
    $script:CatalogById[$c.Id] = $c
    if (-not $script:Themes.ContainsKey($c.Id)) { $script:Themes[$c.Id] = New-WidgetTheme $c }
    # official logo and background from the game's own website (art\brand\<id>-logo.png / <id>-bg.jpg), like Pokopia and Z-A.
    # Missing files just mean the drawn title and sky are used instead.
    $th = $script:Themes[$c.Id]
    $brandDir = Join-Path $script:Here 'art\brand'
    if (-not $th.Logo -and (Test-Path (Join-Path $brandDir "$($c.Id)-logo.png"))) { $th.Logo = "brand\$($c.Id)-logo.png" }
    if (-not $th.Bg -and (Test-Path (Join-Path $brandDir "$($c.Id)-bg.jpg"))) {
        $th.Bg = "brand\$($c.Id)-bg.jpg"
        if ($th.Night) {
            # darken toward the bottom so the cards and text stay readable (same recipe as Z-A)
            $th.Tint = @(@((Join-WidgetColor $th.SkyBottom $th.SkyBottom 0 0x80), 0.0), @((Join-WidgetColor $th.SkyBottom $th.SkyBottom 0 0xCC), 0.25), @((Join-WidgetColor $th.SkyBottom $th.SkyBottom 0 0xF2), 1.0))
        } else {
            # picture stays bright at the top and softens toward the bottom (same recipe as Pokopia)
            $th.Tint = if ($c.BusyArt) { @(@('#66F7FAF4', 0.0), @('#B3F7FAF4', 0.3), @('#E0F7FAF4', 1.0)) }   # very busy picture: wash it out more
                       else { @(@('#00FFFFFF', 0.0), @('#14F7FAF4', 0.16), @('#4DF7FAF4', 0.5), @('#80F7FAF4', 1.0)) }
            $th.CardUp = '#F0FFFEFA'   # cards sit on a full-colour picture, so keep them solid
        }
    }
}
# event types you can switch off in the setup window (any other type is always shown)
$script:Kinds = @('Event', 'Community Day', 'Spotlight Hour', 'Raid', 'Mystery Gift', 'Ranked', 'Tournament', 'DLC', 'Update', 'Release', 'Livestream')

# ---------- Pokemon artwork (official artwork from PokeAPI's sprite collection, cached in .\art) ----------
$script:ArtDir    = Join-Path $script:Here 'art'
$script:ArtBase   = 'https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/other/official-artwork'
$script:ArtFailed = @{}
$script:ArtCache  = @{}
$script:Titles    = @{}   # event key -> "Title (Game)", for the hidden-events menu

function Get-EventArt($ev, [string]$key) {
    # Remember each event's Pokemon, so a list saved without the field still shows the picture.
    if ($ev.PSObject.Properties['pokemon']) {
        $want = if ($ev.pokemon) { "$([int]$ev.pokemon)|$([bool]$ev.shiny)" } else { $null }
        if ($script:State.Art[$key] -ne $want) {
            if ($want) { $script:State.Art[$key] = $want } else { $script:State.Art.Remove($key) }
            $script:ArtChanged = $true
        }
    }
    if (-not $script:State.Art.ContainsKey($key)) { return $null }
    $parts = $script:State.Art[$key].Split('|')
    $id = [int]$parts[0]
    $shiny = $parts[1] -eq 'True'
    if (-not $ev.PSObject.Properties['shiny']) { $ev | Add-Member -Force shiny $shiny }
    $name = if ($shiny) { "shiny-$id.png" } else { "$id.png" }
    $path = Join-Path $script:ArtDir $name
    if (Test-Path $path) { return $path }
    if ($script:ArtFailed[$name]) { return $null }   # don't retry until next launch
    try {
        if (-not (Test-Path $script:ArtDir)) { New-Item -ItemType Directory -Force $script:ArtDir | Out-Null }
        $url = if ($shiny) { "$script:ArtBase/shiny/$id.png" } else { "$script:ArtBase/$id.png" }
        $tmp = "$path.part"
        Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 8
        Move-Item $tmp $path -Force
        return $path
    } catch { $script:ArtFailed[$name] = $true; return $null }
}

function Get-BrandFile([string]$name) {
    if (-not $name) { return $null }
    $p = Join-Path $script:ArtDir $name
    if (Test-Path $p) { return $p } else { return $null }
}

function Get-ArtBitmap([string]$path, [int]$decodeWidth = 260) {
    if ($script:ArtCache.ContainsKey($path)) { return $script:ArtCache[$path] }
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit()
    $bi.UriSource = New-Object System.Uri $path
    $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bi.DecodePixelWidth = $decodeWidth
    $bi.EndInit(); $bi.Freeze()
    $script:ArtCache[$path] = $bi
    return $bi
}

function New-Shape([string]$data, [string]$fill) {
    $p = New-Object System.Windows.Shapes.Path
    $p.Data = [System.Windows.Media.Geometry]::Parse($data)
    $p.Fill = New-Brush $fill
    $p.IsHitTestVisible = $false
    return $p
}

# ---------- window ----------
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pokemon Events" Width="900" Height="780" MinWidth="420" MinHeight="220"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ShowInTaskbar="False" ResizeMode="CanResize" FontFamily="Segoe UI">
  <WindowChrome.WindowChrome>
    <WindowChrome ResizeBorderThickness="10" CaptionHeight="0" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Grid x:Name="Root" Margin="12">
    <Border x:Name="Frame" CornerRadius="20" Background="#FF130C31">
      <Border.Effect>
        <DropShadowEffect BlurRadius="18" ShadowDepth="3" Opacity="0.35" Color="Black"/>
      </Border.Effect>
      <ScrollViewer x:Name="Scroller" VerticalScrollBarVisibility="Hidden">
        <UniformGrid x:Name="List" Rows="1"/>
      </ScrollViewer>
    </Border>
  </Grid>
</Window>
"@

$script:Win      = [Windows.Markup.XamlReader]::Parse($xaml)
$script:Root     = $script:Win.FindName('Root')
$script:Frame    = $script:Win.FindName('Frame')
$script:Scroller = $script:Win.FindName('Scroller')
$script:List     = $script:Win.FindName('List')

# rounded corners clip the scenery
$script:Scroller.Add_SizeChanged({
    param($s, $e)
    $s.Clip = New-Object System.Windows.Media.RectangleGeometry ((New-Object System.Windows.Rect 0, 0, $s.ActualWidth, $s.ActualHeight), 20, 20)
})

$work = [System.Windows.SystemParameters]::WorkArea

# remembered size (fits it on screen if the screen got smaller)
if ($script:State.Width)  { $script:Win.Width  = [math]::Min([double]$script:State.Width,  $work.Width) }
# height: fits the events automatically, unless you dragged the top/bottom edge to pick one (see Update-WidgetHeight)
if ($script:State.UserHeight) { $script:Win.Height = [math]::Min([double]$script:State.UserHeight, $work.Height) }

# position: saved spot if it is still on a screen, else top-right corner
$vLeft = [System.Windows.SystemParameters]::VirtualScreenLeft
$vTop  = [System.Windows.SystemParameters]::VirtualScreenTop
$vW    = [System.Windows.SystemParameters]::VirtualScreenWidth
$vH    = [System.Windows.SystemParameters]::VirtualScreenHeight
$l = $script:State.Left; $t = $script:State.Top
if ($null -ne $l -and $null -ne $t -and $l -ge $vLeft -and $l -le ($vLeft + $vW - 60) -and $t -ge $vTop -and $t -le ($vTop + $vH - 60)) {
    $script:Win.Left = [double]$l; $script:Win.Top = [double]$t
} else {
    $script:Win.Left = $work.Right - $script:Win.Width - 8
    $script:Win.Top  = $work.Top + 8
}
# keep the widget on screen (the 12px transparent margin around the frame may hang over the edge)
if ($script:Win.Left + $script:Win.Width - 12 -gt $vLeft + $vW) { $script:Win.Left = [math]::Max($vLeft, $vLeft + $vW - $script:Win.Width + 12) }
$script:Win.Topmost = $script:State.Topmost

# ---------- sit on the desktop, like the Rainmeter widgets ----------
# Owned by the desktop window, so Win+D / Show desktop leaves it in place, and it drops behind
# other windows when clicked. "Always on top" (right-click menu) switches this off.
Add-Type -Namespace PokeWidget -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string name);
[DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr hwnd, int index, IntPtr value);
[DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr hwnd, int index);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
'@
$script:GWLP_HWNDPARENT = -8

function Set-WidgetDesktopMode {
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $script:Win).Handle
    if ($hwnd -eq [IntPtr]::Zero) { return }
    if ($script:State.Topmost) {
        [void][PokeWidget.Native]::SetWindowLongPtr($hwnd, $script:GWLP_HWNDPARENT, [IntPtr]::Zero)
        $script:Win.Topmost = $true
    } else {
        $script:Win.Topmost = $false
        $desktop = [PokeWidget.Native]::FindWindow('Progman', [NullString]::Value)   # a plain $null would turn into ""
        if ($desktop -ne [IntPtr]::Zero) { [void][PokeWidget.Native]::SetWindowLongPtr($hwnd, $script:GWLP_HWNDPARENT, $desktop) }
        Send-WidgetToBack
    }
}

function Send-WidgetToBack {
    if ($script:State.Topmost) { return }
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $script:Win).Handle
    # HWND_BOTTOM; don't move, resize or activate
    [void][PokeWidget.Native]::SetWindowPos($hwnd, [IntPtr]1, 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
}

# WPF gives ShowInTaskbar=False windows a hidden owner while showing them, so set the desktop
# as owner again once the window is fully up
$script:Win.Add_SourceInitialized({ Set-WidgetDesktopMode })
$script:Win.Add_ContentRendered({ Set-WidgetDesktopMode })
$script:Win.Add_Activated({ Send-WidgetToBack })

# ---------- scenery ----------
function New-DayTitleRow($game, $th) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Height = 78   # same height as the Z-A title row so both columns line up
    # clouds drifting at the right
    $c1 = New-Shape 'M 0,22 A 10,10 0 0 1 13,11 A 13,13 0 0 1 37,9 A 10,10 0 0 1 52,22 Z' '#E6FFFFFF'
    $c1.HorizontalAlignment = 'Right'; $c1.VerticalAlignment = 'Top'; $c1.Margin = New-Thick 0, 4, 6, 0
    $c2 = New-Shape 'M 0,14 A 7,7 0 0 1 9,7 A 9,9 0 0 1 25,6 A 7,7 0 0 1 34,14 Z' '#B3FFFFFF'
    $c2.HorizontalAlignment = 'Right'; $c2.VerticalAlignment = 'Top'; $c2.Margin = New-Thick 0, 24, 66, 0
    [void]$g.Children.Add($c1); [void]$g.Children.Add($c2)
    $t = New-Txt ([string]$game.name) 21 $th.TitleInk 'Bold' $th.TitleFont
    $t.VerticalAlignment = 'Bottom'; $t.TextWrapping = 'NoWrap'
    $t.TextTrimming = 'CharacterEllipsis'; $t.ToolTip = [string]$game.name
    if (-not $th.Logo) { $t.Effect = New-Glow '#FFFFFFFF' 8 0.9 }
    [void]$g.Children.Add($t)
    return $g
}

function New-NightTitleRow($game, $th) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Height = 78
    # stars
    $stars = New-Object System.Windows.Controls.Canvas
    $stars.IsHitTestVisible = $false
    foreach ($s in @(@(14, 8, 2), @(70, 18, 1.5), @(128, 6, 2), @(176, 26, 1.5), @(214, 10, 2.5), @(150, 34, 1.2), @(40, 30, 1.2))) {
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.Width = $s[2]; $e.Height = $s[2]; $e.Fill = New-Brush '#CCFFFFFF'
        [System.Windows.Controls.Canvas]::SetLeft($e, $s[0]); [System.Windows.Controls.Canvas]::SetTop($e, $s[1])
        [void]$stars.Children.Add($e)
    }
    [void]$g.Children.Add($stars)

    # Lumiose skyline with the glowing tower (Z-A only; other night games just get stars)
    if ($th.Skyline) {
    $sky = New-Object System.Windows.Controls.Grid
    $sky.Width = 150; $sky.Height = 78; $sky.HorizontalAlignment = 'Right'; $sky.Margin = New-Thick 0, 0, -4, 0
    $sky.IsHitTestVisible = $false
    $city = New-Shape ('M 0,78 L 0,62 L 14,62 L 14,54 L 30,54 L 30,66 L 44,66 L 44,50 L 58,50 L 58,78 Z ' +
                       'M 112,78 L 112,58 L 124,58 L 124,64 L 138,64 L 138,56 L 150,56 L 150,78 Z') '#FF2A1B5E'
    $tower = New-Shape 'M 68,78 L 77,40 L 81,20 L 84,6 L 87,20 L 91,40 L 100,78 Z' '#FF34236F'
    $beam = New-Shape 'M 76,46 L 92,46 L 91.4,49 L 76.6,49 Z M 79,30 L 89,30 L 88.4,32.5 L 79.6,32.5 Z' '#FFFFE45C'
    $beam.Opacity = 0.9
    $tip = New-Object System.Windows.Shapes.Ellipse
    $tip.Width = 6; $tip.Height = 6; $tip.Fill = New-Brush '#FFFFE45C'
    $tip.HorizontalAlignment = 'Left'; $tip.VerticalAlignment = 'Top'; $tip.Margin = New-Thick 81, 2, 0, 0
    $tip.Effect = New-Glow '#FFFFE45C' 14 1
    $windows = New-Shape 'M 4,66 h 3 v 3 h -3 Z M 20,58 h 3 v 3 h -3 Z M 48,56 h 3 v 3 h -3 Z M 48,64 h 3 v 3 h -3 Z M 128,68 h 3 v 3 h -3 Z M 116,62 h 3 v 3 h -3 Z' '#99FF5FB0'
    foreach ($x in @($city, $tower, $beam, $tip, $windows)) { [void]$sky.Children.Add($x) }
    [void]$g.Children.Add($sky)
    }

    $t = New-Txt ([string]$game.name) 22 $th.TitleInk 'SemiBold' $th.TitleFont
    $t.FontStretch = [System.Windows.FontStretches]::Condensed
    $t.VerticalAlignment = 'Bottom'; $t.TextWrapping = 'NoWrap'
    $t.Effect = New-Glow $th.TitleInk 12 0.55
    $t.TextTrimming = 'CharacterEllipsis'; $t.ToolTip = [string]$game.name
    [void]$g.Children.Add($t)
    return $g
}

function New-LogoRow([string]$path, $th, [string]$name) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Height = 104; $g.Margin = New-Thick 0, 0, 0, 2
    $img = New-Object System.Windows.Controls.Image
    $img.Source = Get-ArtBitmap $path 520
    $img.Height = 96; $img.Stretch = 'Uniform'
    $img.HorizontalAlignment = 'Center'; $img.VerticalAlignment = 'Center'
    $img.Effect = New-Glow $(if ($th.Night) { '#FF000000' } elseif ($th.Shadow) { $th.Shadow } else { '#FF2D5A2A' }) 14 0.45
    $img.IsHitTestVisible = $false
    [System.Windows.Automation.AutomationProperties]::SetName($img, $name)
    [void]$g.Children.Add($img)
    return $g
}

function New-Hills {
    $g = New-Object System.Windows.Controls.Grid
    $g.Height = 30
    $back = New-Shape 'M 0,30 L 0,12 C 50,2 110,0 170,10 C 230,20 300,4 376,8 L 376,30 Z' '#FF8DCB78'
    $front = New-Shape 'M 0,30 L 0,22 C 70,10 140,14 210,22 C 270,28 330,14 376,18 L 376,30 Z' '#FF6FB65E'
    foreach ($p in @($back, $front)) { $p.Stretch = 'Fill'; [void]$g.Children.Add($p) }
    return $g
}

# ---------- event cards ----------
function New-Progress([double]$fraction, $th, [string]$color) {
    $f = [math]::Min(1.0, [math]::Max(0.03, $fraction))
    $g = New-Object System.Windows.Controls.Grid
    $g.Height = 4; $g.Margin = New-Thick 0, 8, 0, 0
    $a = New-Object System.Windows.Controls.ColumnDefinition; $a.Width = New-Object System.Windows.GridLength $f, ([System.Windows.GridUnitType]::Star)
    $b = New-Object System.Windows.Controls.ColumnDefinition; $b.Width = New-Object System.Windows.GridLength (1.0 - $f), ([System.Windows.GridUnitType]::Star)
    $g.ColumnDefinitions.Add($a); $g.ColumnDefinitions.Add($b)
    $track = New-Object System.Windows.Controls.Border
    $track.Background = New-Brush $th.Track; $track.CornerRadius = New-Radius 2
    [System.Windows.Controls.Grid]::SetColumnSpan($track, 2)
    $fill = New-Object System.Windows.Controls.Border
    $fill.Background = New-Brush $color; $fill.CornerRadius = New-Radius 2
    if ($th.Night) { $fill.Effect = New-Glow $color 8 0.9 }
    [void]$g.Children.Add($track); [void]$g.Children.Add($fill)
    return $g
}

function New-EventCard($item, $th, [bool]$isNow, $now) {
    $ev = $item.Ev; $start = $item.Start; $end = $item.End

    # colour of the countdown: green/yellow normally, orange on the last day, blue/pink when upcoming
    $soon = ($isNow -and $end -and ($end - $now).TotalHours -lt 24)
    $numColor = $th.Accent
    if ($soon) { $numColor = $th.Soon }
    if (-not $isNow) { $numColor = $th.Up }

    $card = New-Object System.Windows.Controls.Border
    if ($th.Night) {
        $card.BorderThickness = New-Thick 3, 0, 0, 0
        $card.BorderBrush = New-Brush $(if ($soon) { $th.Soon } elseif ($isNow) { $th.Accent } else { $th.Up })
        $card.Background = New-Brush $th.CardBg
        $card.CornerRadius = New-Object System.Windows.CornerRadius 0, 8, 8, 0
        $card.Padding = New-Thick 12, 8, 12, 9
        $card.Margin = New-Thick 0, 5, 0, 5
    } else {
        $card.Background = New-Brush $(if ($isNow) { $th.Card } else { $th.CardUp })
        $card.BorderBrush = New-Brush $th.CardEdge
        $card.BorderThickness = New-Thick 0, 0, 0, 2.5
        $card.CornerRadius = New-Radius 14
        $card.Padding = New-Thick 12, 9, 12, 10
        $card.Margin = New-Thick 0, 4, 0, 4
    }
    # last day: the one loud thing on the widget, an orange outline that glows
    if ($soon) {
        if (-not $th.Night) { $card.BorderBrush = New-Brush $th.Soon; $card.BorderThickness = New-Thick 2, 2, 2, 2 }
        $card.Effect = New-Glow $th.Soon 16 0.75
    }

    $grid = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::Auto
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength 1, ([System.Windows.GridUnitType]::Star)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
    $grid.ColumnDefinitions.Add($c0); $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)
    $portrait = New-Portrait $item $th
    [System.Windows.Controls.Grid]::SetColumn($portrait, 0)
    [System.Windows.Controls.Grid]::SetRowSpan($portrait, 2)
    [void]$grid.Children.Add($portrait)
    $r1 = New-Object System.Windows.Controls.RowDefinition; $r2 = New-Object System.Windows.Controls.RowDefinition
    $r2.Height = [System.Windows.GridLength]::Auto
    $grid.RowDefinitions.Add($r1); $grid.RowDefinitions.Add($r2)

    $left = New-Object System.Windows.Controls.StackPanel

    # title gets the full width (only the rare New badge sits on its line)
    if ($th.Night) {
        $title = New-Txt ([string]$ev.title) 15.5 $th.Ink 'SemiBold' 'Bahnschrift'
    } else {
        $title = New-Txt ([string]$ev.title) 13.5 $th.Ink 'SemiBold' $th.BodyFont
    }
    $chips = @()
    $seenAt = $script:State.Seen[$item.Key]
    if ($seenAt -and ($now - [DateTimeOffset]::Parse($seenAt, $script:Inv)).TotalDays -lt $script:NewForDays) {
        $badge = New-Object System.Windows.Controls.Border
        $badge.Background = New-Brush '#FFFF5A5F'; $badge.CornerRadius = New-Radius 6
        $badge.Padding = New-Thick 6, 0, 6, 1
        $badge.Child = New-Txt 'New' 11 '#FFFFFFFF' 'Bold'
        $chips += $badge
    }
    foreach ($chip in $chips) {
        $chip.Margin = New-Thick 6, 0, 0, 0
        $holder = New-Object System.Windows.Documents.InlineUIContainer $chip
        $holder.BaselineAlignment = 'Center'
        $title.Inlines.Add($holder)
    }
    [void]$left.Children.Add($title)

    $d = New-Txt ([string]$ev.details) 11 $th.Muted
    $d.Margin = New-Thick 0, 2, 0, 0
    $d.LineHeight = 15
    [void]$left.Children.Add($d)

    if ($ev.code) {
        $pill = New-Object System.Windows.Controls.Border
        $pill.CornerRadius = New-Radius 8
        $pill.Padding = New-Thick 8, 3, 8, 3
        $pill.Margin = New-Thick 0, 7, 0, 0
        $pill.HorizontalAlignment = 'Left'
        $pill.Cursor = [System.Windows.Input.Cursors]::Hand
        $pill.ToolTip = 'Click to copy the code'
        $pill.Tag = [string]$ev.code
        if ($th.Night) {
            $pill.BorderBrush = New-Brush $th.Accent; $pill.BorderThickness = New-Thick 1, 1, 1, 1
            $codeText = New-Txt ([string]$ev.code) 12 $th.Accent 'Bold' 'Consolas'
        } else {
            $pill.Background = New-Brush $th.Accent
            $codeText = New-Txt ([string]$ev.code) 12 '#FFFFFFFF' 'Bold' 'Consolas'
        }
        $pill.Child = $codeText
        $pill.Add_MouseLeftButtonDown({
            param($s, $e)
            $e.Handled = $true
            $script:SkipDrag = $true
            try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Child.Text = "Copied $([char]0x2713)" }
            catch { $s.Child.Text = "Couldn't copy" }
            # switch back to the code after 2 seconds
            $back = New-Object System.Windows.Threading.DispatcherTimer
            $back.Interval = [TimeSpan]::FromSeconds(2); $back.Tag = $s
            $back.Add_Tick({ param($ts, $ea) $ts.Stop(); $ts.Tag.Child.Text = [string]$ts.Tag.Tag })
            $back.Start()
        })
        [void]$left.Children.Add($pill)
    }

    # right side: countdown
    $right = New-Object System.Windows.Controls.StackPanel
    $right.Margin = New-Thick 12, 0, 0, 0
    $right.VerticalAlignment = 'Top'
    $numFont = $th.NumFont
    if ($isNow -and $end) {
        $lead = 'ends in'; $num = Format-WidgetSpan ($end - $now); $date = $end.ToLocalTime().ToString('ddd d MMM', $script:Inv)
    } elseif ($isNow) {
        $lead = ''; $num = 'ongoing'; $date = ''
    } else {
        $lead = 'starts in'; $num = Format-WidgetSpan ($start - $now)
        if ($ev.approx) { $num = '~' + $num }   # date not confirmed yet
        $date = $start.ToLocalTime().ToString('ddd d MMM', $script:Inv) + $(if ($ev.approx) { ', tbc' } else { '' })
    }
    if ($soon) { $lead = 'Last day, ends in' }

    # what kind of event it is, sitting above the countdown
    if ($ev.kind) {
        $tag = New-Object System.Windows.Controls.Border
        $tag.Background = New-Brush $th.Tag; $tag.CornerRadius = New-Radius 6
        $tag.Padding = New-Thick 6, 0, 6, 1; $tag.Margin = New-Thick 0, 0, 0, 3
        $tag.HorizontalAlignment = 'Right'
        $tag.Child = New-Txt ([string]$ev.kind) 11 $(if ($th.Night) { $th.Muted } else { $th.Accent }) 'SemiBold'
        [void]$right.Children.Add($tag)
    }

    if ($soon) { $tLead = New-Txt $lead 11 $th.Soon 'Bold' } else { $tLead = New-Txt $lead 11 $th.Muted }
    $tNum  = New-Txt $num 19 $numColor 'Bold' $numFont
    if ($th.Night) { $tNum.FontStretch = [System.Windows.FontStretches]::Condensed; $tNum.FontWeight = [System.Windows.FontWeights]::SemiBold; $tNum.Effect = New-Glow $numColor 10 0.7 }
    $tDate = New-Txt $date 11 $th.Muted
    foreach ($x in @($tLead, $tNum, $tDate)) { $x.TextAlignment = 'Right'; $x.HorizontalAlignment = 'Right'; $x.TextWrapping = 'NoWrap'; [void]$right.Children.Add($x) }

    [System.Windows.Controls.Grid]::SetColumn($left, 1)
    [System.Windows.Controls.Grid]::SetColumn($right, 2)
    [void]$grid.Children.Add($left); [void]$grid.Children.Add($right)

    # how much time is left: full bar = plenty of time, nearly empty = hurry
    if ($isNow -and $end -and $start -and $end -gt $start) {
        $bar = New-Progress (($end - $now).TotalSeconds / ($end - $start).TotalSeconds) $th $numColor
        [System.Windows.Controls.Grid]::SetRow($bar, 1)
        [System.Windows.Controls.Grid]::SetColumn($bar, 1)
        [System.Windows.Controls.Grid]::SetColumnSpan($bar, 2)
        [void]$grid.Children.Add($bar)
    }

    # hover to show a small x that hides this event (e.g. a gift you've already claimed)
    $layer = New-Object System.Windows.Controls.Grid
    [void]$layer.Children.Add($grid)
    $hide = New-Object System.Windows.Controls.Border
    $hide.Width = 22; $hide.Height = 22; $hide.CornerRadius = New-Radius 11
    $hide.Background = New-Brush $(if ($th.Night) { $th.Raised } else { '#FFFFFFFF' })
    $hide.BorderBrush = New-Brush $(if ($th.Night) { '#66FFFFFF' } else { $th.CardEdge }); $hide.BorderThickness = New-Thick 1, 1, 1, 1
    $hide.HorizontalAlignment = 'Left'; $hide.VerticalAlignment = 'Top'
    $hide.Margin = New-Thick -8, -6, 0, 0   # top-left, over the portrait, clear of the type tag
    $hide.Cursor = [System.Windows.Input.Cursors]::Hand
    $hide.ToolTip = 'Hide this event (e.g. already claimed). Right-click the widget to bring hidden events back.'
    $hide.Visibility = 'Collapsed'
    $hide.Tag = $item.Key
    $x = New-Txt ([string][char]0x2715) 11 $(if ($th.Night) { '#FFFFFFFF' } else { '#FF5F6E55' }) 'Bold'
    $x.HorizontalAlignment = 'Center'; $x.VerticalAlignment = 'Center'; $x.TextWrapping = 'NoWrap'
    $hide.Child = $x
    $hide.Add_MouseLeftButtonDown({
        param($s, $e)
        $e.Handled = $true
        $script:SkipDrag = $true
        $key = [string]$s.Tag
        $script:State.Hidden[$key] = $(if ($script:Titles[$key]) { $script:Titles[$key] } else { $key })
        Save-WidgetState
        Update-Widget
    })
    [void]$layer.Children.Add($hide)
    $card.Tag = $hide
    $card.Add_MouseEnter({ param($s, $e) $s.Tag.Visibility = 'Visible' })
    $card.Add_MouseLeave({ param($s, $e) $s.Tag.Visibility = 'Collapsed' })

    $card.Child = $layer
    return $card
}

# ---------- icons for events without a Pokemon (same outlined style as a Poke Ball) ----------
function Get-EventIconName($ev) {
    $text = ("{0} {1}" -f $ev.title, $ev.details).ToLowerInvariant()
    $kind = [string]$ev.kind
    if ($kind -match 'DLC|Update|Release') { return 'dlc' }
    if ($kind -eq 'Livestream') { return 'tv' }
    if ($kind -eq 'Tournament') { return 'trophy' }
    if ($text -match 'furniture|chair|rug|bed\b|table|sofa|decor|fireplace|stool|dresser|chest|lamp') { return 'furniture' }
    if ($text -match 'ball|revive|restore|potion|item|candy|berr|bundle') { return 'bag' }
    if ($kind -eq 'Mystery Gift') { return 'gift' }
    if ($kind -eq 'Ranked') { return 'trophy' }
    return 'star'
}

function New-IconPart([string]$data, [string]$fill, [bool]$outline = $true) {
    $p = New-Shape $data $fill
    if ($outline) {
        $p.Stroke = New-Brush '#FF2B2B33'; $p.StrokeThickness = 1.8
        $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'
    }
    return $p
}

function New-EventIcon([string]$name) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Width = 30; $g.Height = 30
    $parts = switch ($name) {
        'gift' {
            (New-IconPart 'M 5,14 H 25 V 27 H 5 Z' '#FFFF6B93'),
            (New-IconPart 'M 3,9 H 27 V 14 H 3 Z' '#FFFF8FAE'),
            (New-IconPart 'M 13.5,9 H 16.5 V 27 H 13.5 Z' '#FFFFD54A' $false),
            (New-IconPart 'M 15,9 C 11,2 5,5 9,9 Z M 15,9 C 19,2 25,5 21,9 Z' '#FFFFD54A')
        }
        'furniture' {
            (New-IconPart 'M 8,5 H 22 A 3,3 0 0 1 25,8 V 17 H 5 V 8 A 3,3 0 0 1 8,5 Z' '#FFF2A541'),
            (New-IconPart 'M 7,16 H 23 V 22 H 7 Z' '#FFFFC978'),
            (New-IconPart 'M 2,13 A 2.5,2.5 0 0 1 7,13 V 23 H 2 Z M 23,13 A 2.5,2.5 0 0 1 28,13 V 23 H 23 Z' '#FFE08A2E'),
            (New-IconPart 'M 4,23 H 7 V 27 H 4 Z M 23,23 H 26 V 27 H 23 Z' '#FF8A5523')
        }
        'bag' {
            (New-IconPart 'M 11,8 V 5.5 A 2,2 0 0 1 13,3.5 H 17 A 2,2 0 0 1 19,5.5 V 8' '#00000000'),
            (New-IconPart 'M 5,12 A 4,4 0 0 1 9,8 H 21 A 4,4 0 0 1 25,12 V 24 A 3,3 0 0 1 22,27 H 8 A 3,3 0 0 1 5,24 Z' '#FFEFA742'),
            (New-IconPart 'M 5,12 A 4,4 0 0 1 9,8 H 21 A 4,4 0 0 1 25,12 V 16 H 5 Z' '#FFC97B28'),
            (New-IconPart 'M 12.5,14 H 17.5 V 19 H 12.5 Z' '#FFFFE08A')
        }
        'dlc' {
            (New-IconPart 'M 5,11 L 15,6 L 25,11 L 25,23 L 15,28 L 5,23 Z' '#FF8E7CF0'),
            (New-IconPart 'M 5,11 L 15,6 L 25,11 L 15,16 Z' '#FFB8ABFF'),
            (New-IconPart 'M 15,16 V 28' '#00000000'),
            (New-IconPart 'M 24,1 Q 24.6,4.4 28,5 Q 24.6,5.6 24,9 Q 23.4,5.6 20,5 Q 23.4,4.4 24,1 Z' '#FFFFE45C')
        }
        'tv' {
            (New-IconPart 'M 4,8 H 26 A 2,2 0 0 1 28,10 V 22 A 2,2 0 0 1 26,24 H 4 A 2,2 0 0 1 2,22 V 10 A 2,2 0 0 1 4,8 Z' '#FF6FB7FF'),
            (New-IconPart 'M 10,3 L 15,8 L 20,3' '#00000000'),
            (New-IconPart 'M 12,12 L 19.5,16 L 12,20 Z' '#FFFFFFFF'),
            (New-IconPart 'M 9,24 L 8,27 M 21,24 L 22,27' '#00000000')
        }
        'trophy' {
            (New-IconPart 'M 8,7 A 4,4 0 0 1 4,11 A 4,4 0 0 0 9,15 M 22,7 A 4,4 0 0 0 26,11 A 4,4 0 0 1 21,15' '#00000000'),
            (New-IconPart 'M 8,4 H 22 V 11 A 7,7 0 0 1 8,11 Z' '#FFFFCC33'),
            (New-IconPart 'M 13.5,18 H 16.5 V 22 H 13.5 Z' '#FFE0A81C'),
            (New-IconPart 'M 9,22 H 21 V 26.5 H 9 Z' '#FFB07A2A')
        }
        default {
            (New-IconPart 'M 15,3 L 18.5,10.8 L 27,11.5 L 20.6,17.1 L 22.5,25.5 L 15,21 L 7.5,25.5 L 9.4,17.1 L 3,11.5 L 11.5,10.8 Z' '#FFFFD54A')
        }
    }
    foreach ($p in $parts) { [void]$g.Children.Add($p) }
    return $g
}

# Round portrait of the event's Pokemon (popping out of its circle); a type icon when no Pokemon fits.
function New-Portrait($item, $th) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Width = 58; $g.Height = 58; $g.Margin = New-Thick 0, 1, 11, 0; $g.VerticalAlignment = 'Top'
    $g.IsHitTestVisible = $false

    $circle = New-Object System.Windows.Shapes.Ellipse
    $circle.Width = 56; $circle.Height = 56
    if ($th.Night) {
        $circle.Fill = New-Brush '#24FFFFFF'
        $circle.Stroke = New-Brush $(if ($item.Ev.shiny) { '#AAFFE45C' } else { '#38FFFFFF' }); $circle.StrokeThickness = 1.2
    } else {
        $circle.Fill = New-Brush $th.Circle
    }
    [void]$g.Children.Add($circle)

    $drawn = $false
    if ($item.Art) {
        try {
            $img = New-Object System.Windows.Controls.Image
            $img.Source = Get-ArtBitmap $item.Art
            $img.Width = 72; $img.Height = 72
            $img.Margin = New-Thick -7, -12, -7, -2   # head pops out over the top of the circle
            $img.Stretch = 'Uniform'
            $img.Effect = New-Glow $(if ($th.Night) { '#FF0B0620' } else { $th.Shadow }) 6 0.35
            [System.Windows.Automation.AutomationProperties]::SetName($img, "Picture for $([string]$item.Ev.title)")
            [void]$g.Children.Add($img)
            $drawn = $true
        } catch { }
    }
    if (-not $drawn) {
        $icon = New-EventIcon (Get-EventIconName $item.Ev)
        $icon.LayoutTransform = New-Object System.Windows.Media.ScaleTransform 1.3, 1.3
        $icon.Opacity = $(if ($th.Night) { 0.92 } else { 1.0 })
        [void]$g.Children.Add($icon)
    }

    if ($item.Ev.shiny) {
        foreach ($sp in @(@(15, -2, -2, 0), @(9, 16, -5, 0))) {
            $star = New-Shape 'M 7,0 Q 8,6 14,7 Q 8,8 7,14 Q 6,8 0,7 Q 6,6 7,0 Z' '#FFFFE45C'
            $star.Width = $sp[0]; $star.Height = $sp[0]; $star.Stretch = 'Fill'
            $star.HorizontalAlignment = 'Right'; $star.VerticalAlignment = 'Top'
            $star.Margin = New-Thick 0, $sp[1], $sp[2], 0
            $star.Effect = New-Glow '#FFFFE45C' 8 0.9
            [void]$g.Children.Add($star)
        }
    }
    return $g
}

function New-SectionLabel([string]$text, $th) {
    if ($th.Night) {
        $t = New-Txt $text 16 '#FFE4DEFF' 'SemiBold' 'Bahnschrift'
        $t.Effect = New-Glow '#FF0B0620' 8 0.9
    } else {
        # sits on the full-colour town picture, so it gets its own cream tag
        $t = New-Txt $text 15 $th.TitleInk 'Bold' $th.BodyFont
        $pillLabel = New-Object System.Windows.Controls.Border
        $pillLabel.Background = New-Brush '#F2FFFDF4'; $pillLabel.CornerRadius = New-Radius 10
        $pillLabel.Padding = New-Thick 10, 1, 10, 3
        $pillLabel.HorizontalAlignment = 'Left'
        $pillLabel.Margin = New-Thick 0, 12, 0, 3
        $pillLabel.Child = $t
        return $pillLabel
    }
    $t.Margin = New-Thick 2, 12, 0, 3
    return $t
}

# ---------- rendering ----------
function Update-Widget {
    $offset = $script:Scroller.VerticalOffset
    # remember where each game's list was scrolled to
    $innerOffsets = @{}
    foreach ($s in $script:SectionCards) { if ($s.Scroll) { $innerOffsets[$s.Id] = $s.Scroll.VerticalOffset } }
    foreach ($row in @($script:List.Children)) { if ($row -is [System.Windows.Controls.Panel]) { $row.Children.Clear() } }
    $script:List.Children.Clear()
    $script:Cells = @(); $script:LayoutKey = $null
    $script:SectionCards = @()   # cards of each game, in order (used to size the widget)
    $script:Titles = @{}
    $now = [DateTimeOffset]::Now

    try {
        if (Test-Path $script:EventsPath) {
            $data = Get-Content $script:EventsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        } else {
            # fresh install: no list yet (the shared feed is still downloading), so every picked game says it's waiting
            $data = [pscustomobject]@{ updated = $null; games = @() }
        }
    } catch {
        $msg = New-Txt "Couldn't read events.json. The widget tries again every minute." 12 '#FFFFFFFF'
        $msg.Margin = New-Thick 18, 18, 18, 18
        [void]$script:List.Children.Add($msg)
        return
    }

    # first-seen tracking for "New" badges. Done for every game in the file (shown or not), and the first time
    # a game shows up (e.g. you just picked it), its events count as already seen, so they don't all say New.
    $seenChanged = $false
    $allGames = @($data.games)
    foreach ($game in $allGames) {
        $prefix = "$($game.id)|"
        $gameFirst = -not @($script:State.Seen.Keys | Where-Object { $_.StartsWith($prefix) }).Count
        foreach ($ev in $game.events) {
            $id  = if ($ev.id) { [string]$ev.id } else { [string]$ev.title }
            $key = "$($game.id)|$id"
            $script:Titles[$key] = "$([string]$ev.title) ($($game.name))"
            if (-not $script:State.Seen.ContainsKey($key)) {
                $script:State.Seen[$key] = if ($gameFirst) { '2000-01-01T00:00:00+00:00' } else { $now.ToString('o') }
                $seenChanged = $true
            }
        }
    }

    # the games you picked, in the setup window's order. A picked game the daily update hasn't covered yet
    # still gets a column that says its events are on the way.
    $byId = @{}; foreach ($game in $allGames) { $byId[[string]$game.id] = $game }
    $games = @()
    foreach ($c in $script:Catalog) {
        if ($script:Settings.Games -notcontains $c.Id) { continue }
        if ($byId.ContainsKey($c.Id)) { $games += $byId[$c.Id] }
        else { $games += [pscustomobject]@{ id = $c.Id; name = $c.Name; events = @(); waiting = $true } }
    }
    if ($games.Count -eq 0) {
        $msg = New-Txt 'No games picked. Right-click here and choose "Choose games & event types".' 13 '#FFFFFFFF'
        $msg.Margin = New-Thick 18, 18, 18, 18
        [void]$script:List.Children.Add($msg)
    }

    for ($gi = 0; $gi -lt $games.Count; $gi++) {
        $game = $games[$gi]
        $th = $script:Themes[[string]$game.id]
        if (-not $th) { $th = New-WidgetTheme @{ Accent = $(if ($game.color) { [string]$game.color } else { '#FF3C9A44' }); Top = '#FFDDEEFF'; Bottom = '#FFF6FAFF' } }

        $current = @(); $upcoming = @(); $cards = @(); $filtered = 0
        foreach ($ev in $game.events) {
            $id  = if ($ev.id) { [string]$ev.id } else { [string]$ev.title }
            $key = "$($game.id)|$id"
            $start = ConvertTo-WidgetDate $ev.start
            $end   = ConvertTo-WidgetDate $ev.end
            if ($end -and $end -le $now) { continue }
            if ($script:State.Hidden.ContainsKey($key)) { continue }   # hidden by you
            if ($ev.kind -and $script:Settings.HiddenKinds -contains [string]$ev.kind) { $filtered++; continue }   # event type switched off in setup
            $item = [pscustomobject]@{ Ev = $ev; Key = $key; Start = $start; End = $end; Art = (Get-EventArt $ev $key) }
            if ($start -and $start -gt $now) { $upcoming += $item } else { $current += $item }
        }

        # each game is a column; its scenery fills the full height of the widget
        $section = New-Object System.Windows.Controls.DockPanel
        $section.LastChildFill = $true
        # logo on top, "+N more" at the bottom, the event list fills the space between
        $content = New-Object System.Windows.Controls.DockPanel
        $content.LastChildFill = $true
        $content.Margin = New-Thick 16, 10, 16, 14

        # official background picture under a tint (falls back to the drawn sky if the picture is missing)
        $cell = New-Object System.Windows.Controls.Grid
        $bgPath = Get-BrandFile $th.Bg
        if ($bgPath) {
            $brush = New-Object System.Windows.Media.ImageBrush (Get-ArtBitmap $bgPath 1400)
            $brush.Stretch = 'UniformToFill'; $brush.AlignmentX = 'Center'; $brush.AlignmentY = 'Top'
            $cell.Background = $brush
            $tint = New-Object System.Windows.Controls.Border
            $tb = New-Object System.Windows.Media.LinearGradientBrush
            $tb.StartPoint = New-Object System.Windows.Point 0.5, 0; $tb.EndPoint = New-Object System.Windows.Point 0.5, 1
            foreach ($stop in $th.Tint) { $tb.GradientStops.Add((New-Object System.Windows.Media.GradientStop (ConvertTo-WidgetColor $stop[0]), $stop[1])) }
            $tint.Background = $tb
            [void]$cell.Children.Add($tint)
        } else {
            $section.Background = New-Object System.Windows.Media.LinearGradientBrush (ConvertTo-WidgetColor $th.SkyTop), (ConvertTo-WidgetColor $th.SkyBottom), 90.0
        }

        # official logo as the game's name (falls back to the drawn title)
        $logoPath = Get-BrandFile $th.Logo
        if ($logoPath) { [void]$content.Children.Add((New-LogoRow $logoPath $th ([string]$game.name))) }
        elseif ($th.Night) { [void]$content.Children.Add((New-NightTitleRow $game $th)) }
        else { [void]$content.Children.Add((New-DayTitleRow $game $th)) }

        if ($current.Count -eq 0 -and $upcoming.Count -eq 0) {
            $emptyText = if ($game.waiting -and $script:Settings.Feed) { 'No events for this game in the shared list yet. It checks for a new list every hour.' }
                         elseif ($game.waiting) { 'Events for this game show up after your next daily update.' }
                         elseif ($filtered -gt 0) { "Nothing to show with your chosen event types ($filtered hidden). Right-click > Choose games & event types to change that." }
                         else { 'Nothing on right now. New events show up here as soon as they are announced.' }
            $empty = New-Txt $emptyText 12 $th.Muted
            if ($th.Night) {
                $empty.Margin = New-Thick 2, 10, 0, 4
                $empty.Effect = New-Glow '#FF0B0620' 8 0.9
            } else {
                # on a bright picture: a cream tag, like the "On now" labels
                $tagE = New-Object System.Windows.Controls.Border
                $tagE.Background = New-Brush '#F2FFFDF4'; $tagE.CornerRadius = New-Radius 10
                $tagE.Padding = New-Thick 10, 6, 10, 7; $tagE.Margin = New-Thick 0, 10, 0, 4
                $tagE.Child = $empty
                $empty = $tagE
            }
            [void]$content.Children.Add($empty)
        }

        # each game's events scroll on their own, so one long list never pushes the other game out of view
        $cardsPanel = New-Object System.Windows.Controls.StackPanel
        if ($current.Count -gt 0) {
            [void]$cardsPanel.Children.Add((New-SectionLabel 'On now' $th))
            foreach ($i in ($current | Sort-Object @{ Expression = { if ($_.End) { $_.End.UtcDateTime } else { [DateTime]::MaxValue } } })) {
                $c = New-EventCard $i $th $true $now; $cards += $c
                [void]$cardsPanel.Children.Add($c)
            }
        }
        if ($upcoming.Count -gt 0) {
            [void]$cardsPanel.Children.Add((New-SectionLabel 'Coming up' $th))
            foreach ($i in ($upcoming | Sort-Object @{ Expression = { $_.Start.UtcDateTime } })) {
                $c = New-EventCard $i $th $false $now; $cards += $c
                [void]$cardsPanel.Children.Add($c)
            }
        }
        $cardScroll = New-Object System.Windows.Controls.ScrollViewer
        $cardScroll.VerticalScrollBarVisibility = 'Hidden'
        # at the top or bottom of this game's list, the wheel scrolls the whole widget instead (rows of games)
        $cardScroll.Add_PreviewMouseWheel({
            param($s, $e)
            $atTop = $s.VerticalOffset -le 0.5
            $atEnd = $s.VerticalOffset -ge $s.ScrollableHeight - 0.5
            if (($e.Delta -gt 0 -and $atTop) -or ($e.Delta -lt 0 -and $atEnd)) {
                $e.Handled = $true
                $script:Scroller.ScrollToVerticalOffset($script:Scroller.VerticalOffset - $e.Delta)
            }
        })
        $cardScroll.Content = $cardsPanel
        [void]$content.Children.Add($cardScroll)
        # "+N more" note, shown when this game has more events than fit
        $moreText = New-Txt '' 12 $(if ($th.Night) { $th.Accent } else { $th.TitleInk }) 'SemiBold'
        $more = New-Object System.Windows.Controls.Border
        $more.HorizontalAlignment = 'Center'; $more.Margin = New-Thick 0, 6, 0, 0
        $more.CornerRadius = New-Radius 10; $more.Padding = New-Thick 10, 1, 10, 3
        if ($th.Night) { $moreText.Effect = New-Glow '#FF0B0620' 8 1 } else { $more.Background = New-Brush '#F2FFFDF4' }
        $more.Child = $moreText
        $more.Visibility = 'Collapsed'
        [void]$content.Children.Add($more)
        foreach ($ch in @($content.Children)) { if ($ch -ne $cardScroll -and $ch -ne $more) { [System.Windows.Controls.DockPanel]::SetDock($ch, 'Top') } }
        [System.Windows.Controls.DockPanel]::SetDock($more, 'Bottom')
        $content.Children.Remove($cardScroll); [void]$content.Children.Add($cardScroll)   # last child fills

        # hills along the bottom of the day column (only with the drawn sky)
        if (-not $th.Night -and -not $bgPath) {
            $hills = New-Hills
            [System.Windows.Controls.DockPanel]::SetDock($hills, 'Bottom')
            [void]$section.Children.Add($hills)
        }

        # last column carries the "updated" note at the bottom (orange when the daily update hasn't run for 2+ days)
        if ($gi -eq $games.Count - 1) {
            $upd = ConvertTo-WidgetDate $data.updated
            if ($upd) {
                $age = $now - $upd
                $txt = if ($age.TotalMinutes -lt 1) { 'Updated just now' } else { 'Updated ' + (Format-WidgetSpan $age) + ' ago' }
                $u = New-Txt $txt 11 $(if ($age.TotalDays -ge 2) { $th.Soon } else { $th.Muted })
                $u.HorizontalAlignment = 'Right'; $u.Margin = New-Thick 0, 0, 18, 12
                [System.Windows.Controls.DockPanel]::SetDock($u, 'Bottom')
                [void]$section.Children.Add($u)
            }
        }

        [void]$section.Children.Add($content)
        [void]$cell.Children.Add($section)
        $script:Cells += $cell   # placed into rows by Update-WidgetLayout
        $entry = @{ Id = [string]$game.id; Cell = $cell; Cards = $cards; Scroll = $cardScroll; Panel = $cardsPanel; More = $more }
        $cardScroll.Tag = $entry
        $cardScroll.Add_ScrollChanged({ param($s, $e) Update-MoreNote $s.Tag })
        $script:SectionCards += , $entry
    }

    # forget hidden events that are no longer in the list
    foreach ($k in @($script:State.Hidden.Keys)) { if (-not $script:Titles.ContainsKey($k)) { $script:State.Hidden.Remove($k); $seenChanged = $true } }

    if ($seenChanged -or $script:ArtChanged) { $script:ArtChanged = $false; Save-WidgetState }
    $script:Scroller.UpdateLayout()
    $script:Scroller.ScrollToVerticalOffset($offset)
    if (Get-Command Update-WidgetLayout -ErrorAction SilentlyContinue) { Update-WidgetLayout; Update-WidgetHeight }
    foreach ($s in $script:SectionCards) { if ($innerOffsets.ContainsKey($s.Id)) { $s.Scroll.ScrollToVerticalOffset($innerOffsets[$s.Id]) } }
}

# ---------- interactions ----------
# Drag anywhere to move. The scroll area marks clicks as handled, so listen for handled clicks too;
# clicks on a code chip set SkipDrag so they copy instead of dragging.
$script:SkipDrag = $false
$script:DragTried = $false
$dragHandler = [System.Windows.Input.MouseButtonEventHandler]{
    param($s, $e)
    if ($script:SkipDrag) { $script:SkipDrag = $false; return }
    $script:DragTried = $true
    if ($e.ButtonState -ne [System.Windows.Input.MouseButtonState]::Pressed) { return }
    try { $script:Win.DragMove() } catch { }
    $script:State.Left = $script:Win.Left; $script:State.Top = $script:Win.Top
    Save-WidgetState
}
$script:Win.AddHandler([System.Windows.UIElement]::MouseLeftButtonDownEvent, $dragHandler, $true)

# ---------- resizing ----------
# Drag an edge or corner to resize. The layout reflows to the new size: text rewraps,
# backgrounds fill the space, and when it gets narrow the games stack on top of each other.
# If there are more events than fit, scroll with the mouse wheel.
$script:MinColumn = 360   # each game column is at least this wide; more games than fit wrap onto more rows

function Update-WidgetLayout {
    $w = $script:Win.ActualWidth
    if ($w -le 0) { $w = $script:Win.Width }
    $n = $script:Cells.Count
    if ($n -eq 0) { $script:LayoutRows = 1; $script:LayoutCols = 1; return }
    $maxCols = [math]::Max(1, [math]::Floor(($w - 24) / $script:MinColumn))
    # balance the rows: 5 games in a 4-wide widget become 3 + 2, not 4 + 1
    $rows = [math]::Ceiling($n / [math]::Min($n, $maxCols))
    $cols = [math]::Ceiling($n / $rows)
    $script:LayoutRows = $rows; $script:LayoutCols = $cols
    if ($script:LayoutKey -eq "$cols") { return }   # already laid out like this
    $script:LayoutKey = "$cols"
    # each row is its own grid, so a shorter last row spreads its games over the full width (no empty gap)
    foreach ($row in @($script:List.Children)) { if ($row -is [System.Windows.Controls.Panel]) { $row.Children.Clear() } }
    $script:List.Children.Clear()
    $script:List.Rows = 0; $script:List.Columns = 1
    for ($r = 0; $r -lt $rows; $r++) {
        $rowGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
        $rowGrid.Rows = 1
        for ($i = $r * $cols; $i -lt [math]::Min($n, ($r + 1) * $cols); $i++) { [void]$rowGrid.Children.Add($script:Cells[$i]) }
        [void]$script:List.Children.Add($rowGrid)
    }
}
$script:LayoutRows = 1; $script:LayoutCols = 1; $script:Cells = @(); $script:LayoutKey = $null

# Height follows the events. Each game shows up to 6 events in one row (3 each when there are more rows,
# so more games stay in view); past that, its list scrolls and a "+N more" note says so.
$script:MaxEventsShown = 6
$script:MaxEventsStacked = 3
$script:SectionCards = @()

# "+N more below" under a game's list: counts the cards past the bottom of what you can see.
# Updates as you scroll, and disappears once you reach the end.
function Update-MoreNote($s) {
    if (-not $s -or -not $s.Scroll) { return }
    $vp = $s.Scroll.ViewportHeight
    if ($vp -le 0) { return }
    $edge = $s.Scroll.VerticalOffset + $vp + 2
    $below = 0
    foreach ($c in $s.Cards) {
        if ($c.ActualHeight -le 0) { continue }
        if ($c.TranslatePoint((New-Object System.Windows.Point 0, $c.ActualHeight), $s.Panel).Y -gt $edge) { $below++ }
    }
    if ($below -gt 0) {
        $s.More.Child.Text = "+$below more below, scroll to see " + $(if ($below -eq 1) { 'it' } else { 'them' })
        $s.More.Visibility = 'Visible'
    } else {
        $s.More.Visibility = 'Collapsed'
    }
}

function Set-WidgetOnScreen {
    # keep the bottom above the taskbar
    $h = $script:Win.Height
    $onPrimary = ($script:Win.Left -ge $work.Left - 50 -and $script:Win.Left -lt $work.Right)
    $bottom = if ($onPrimary) { $work.Bottom } else { $vTop + $vH }
    if ($script:Win.Top + $h -gt $bottom) { $script:Win.Top = [math]::Max($(if ($onPrimary) { $work.Top } else { $vTop }), $bottom - $h) }
}

$script:AutoHeight = $null   # the last height the widget picked for itself

function Update-WidgetHeight {
    if (-not $script:Win.IsVisible) { return }   # nothing to measure until the widget is on screen

    if ($script:State.UserHeight) {
        # you picked the height: each game's list fills its share of it and scrolls
        foreach ($s in $script:SectionCards) { $s.Scroll.MaxHeight = [double]::PositiveInfinity }
        $rowsH = if ($script:LayoutRows -gt 2) { $script:LayoutRows * 260 } else { 0 }
        $script:List.Height = [math]::Max([math]::Max(150, $script:Win.Height - 24), $rowsH)
        $script:Win.UpdateLayout()
        foreach ($s in $script:SectionCards) { Update-MoreNote $s }
        $script:Win.UpdateLayout()
        Set-WidgetOnScreen
        return
    }

    # automatic: fit the events, up to 6 per game (3 each when stacked)
    $script:List.Height = [double]::NaN
    $limit = if ($script:LayoutRows -gt 1) { $script:MaxEventsStacked } else { $script:MaxEventsShown }
    foreach ($s in $script:SectionCards) { $s.Scroll.MaxHeight = [double]::PositiveInfinity; $s.More.Visibility = 'Collapsed' }
    $script:Win.UpdateLayout()
    foreach ($s in $script:SectionCards) {
        if ($s.Cards.Count -gt $limit) {
            $c = $s.Cards[$limit - 1]
            $s.Scroll.MaxHeight = $c.TranslatePoint((New-Object System.Windows.Point 0, $c.ActualHeight), $s.Panel).Y + 6
        }
    }
    $script:Win.UpdateLayout()
    foreach ($s in $script:SectionCards) { Update-MoreNote $s }
    $script:Win.UpdateLayout()

    # DesiredSize, not ActualHeight: the grid stretches to fill a tall window, which would stop it ever shrinking
    $h = [math]::Ceiling([math]::Min($script:List.DesiredSize.Height + 24, $work.Height))   # 24 = space around the frame
    $h = [math]::Max($h, $script:Win.MinHeight)
    $script:AutoHeight = $h
    if ([math]::Abs($script:Win.Height - $h) -ge 1) { $script:Win.Height = $h }
    Set-WidgetOnScreen
}

$script:HeightTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:HeightTimer.Interval = [TimeSpan]::FromMilliseconds(60)
$script:HeightTimer.Add_Tick({ $script:HeightTimer.Stop(); Update-WidgetHeight })
$script:Win.Add_Loaded({ Update-WidgetHeight })

function Save-WidgetSize {
    $script:ResizeTimer.Stop()
    $script:State.Width = $script:Win.ActualWidth; $script:State.Height = $script:Win.ActualHeight
    $script:State.Left = $script:Win.Left; $script:State.Top = $script:Win.Top
    Save-WidgetState
}

$script:ResizeTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ResizeTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:ResizeTimer.Add_Tick({ Save-WidgetSize })
$script:Win.Add_SizeChanged({
    param($s, $e)
    if ($e.HeightChanged -and $script:Win.IsVisible) {
        # a height the widget didn't pick itself means you dragged the top or bottom edge
        $ah = $script:Win.ActualHeight
        if ($script:State.UserHeight -or ($null -ne $script:AutoHeight -and [math]::Abs($ah - $script:AutoHeight) -gt 2)) {
            $script:State.UserHeight = $ah
        }
    }
    if ($e.WidthChanged) { Update-WidgetLayout }
    # refit right after (text rewraps at a new width; lists refill at a new height)
    $script:HeightTimer.Stop(); $script:HeightTimer.Start()
    $script:ResizeTimer.Stop(); $script:ResizeTimer.Start()
})

# ---------- setup window: pick your games and event types ----------
# Opens by itself the first time (no settings.json yet), and from right-click > Choose games & event types.
$script:SetupXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pokemon widget setup" Width="700" Height="800" MinHeight="420"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" Topmost="True" ShowInTaskbar="True" FontFamily="Segoe UI">
  <Window.Resources>
    <Style x:Key="Pick" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Bd" CornerRadius="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}"
                    Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderThickness" Value="2.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" CornerRadius="11" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border Margin="16" CornerRadius="20" Background="#FFF7F6FB">
    <Border.Effect><DropShadowEffect BlurRadius="22" ShadowDepth="4" Opacity="0.35" Color="Black"/></Border.Effect>
    <DockPanel>
      <Border x:Name="Header" DockPanel.Dock="Top" CornerRadius="20,20,0,0" Padding="26,20,20,20">
        <Border.Background>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#FF55308F" Offset="0"/><GradientStop Color="#FF2A6FB0" Offset="0.55"/><GradientStop Color="#FF3C9A44" Offset="1"/>
          </LinearGradientBrush>
        </Border.Background>
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <Grid Width="40" Height="40" Margin="0,0,14,0" VerticalAlignment="Center">
            <Ellipse Fill="White" Stroke="#FF2B2B33" StrokeThickness="2.2"/>
            <Path Data="M 1.1,20 A 18.9,18.9 0 0 1 38.9,20 Z" Fill="#FFFF4D4D" Stroke="#FF2B2B33" StrokeThickness="2.2"/>
            <Ellipse Width="13" Height="13" Fill="White" Stroke="#FF2B2B33" StrokeThickness="2.2"/>
          </Grid>
          <StackPanel Grid.Column="1" VerticalAlignment="Center">
            <TextBlock x:Name="HeadTitle" Text="Choose what your widget shows" FontSize="21" FontWeight="Bold" Foreground="White"/>
            <TextBlock Text="Pick your games, then switch off any event types you don't care about." FontSize="12.5" Foreground="#E6FFFFFF" Margin="0,3,0,0" TextWrapping="Wrap"/>
          </StackPanel>
          <Border x:Name="CloseX" Grid.Column="2" Width="30" Height="30" CornerRadius="15" Background="#33FFFFFF" Cursor="Hand" VerticalAlignment="Top" ToolTip="Close without saving">
            <TextBlock x:Name="CloseGlyph" FontSize="13" Foreground="White" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
        </Grid>
      </Border>
      <Border DockPanel.Dock="Bottom" BorderBrush="#FFE4E1EE" BorderThickness="0,1,0,0" Padding="26,14,22,18">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBlock x:Name="Note" FontSize="11.5" Foreground="#FF6A6880" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,14,0"/>
          <Button x:Name="CancelBtn" Grid.Column="1" Style="{StaticResource Btn}" Content="Cancel" Padding="18,8" Margin="0,0,10,0"
                  Background="Transparent" BorderBrush="#FFD5D1E3" BorderThickness="1.5" Foreground="#FF4A4760" FontSize="13" FontWeight="SemiBold"/>
          <Button x:Name="SaveBtn" Grid.Column="2" Style="{StaticResource Btn}" Content="Save" Padding="26,8" IsDefault="True"
                  Background="#FF4B3AA8" BorderThickness="0" Foreground="White" FontSize="13" FontWeight="SemiBold"/>
        </Grid>
      </Border>
      <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="0,0,6,0">
        <StackPanel x:Name="Body" Margin="26,6,20,16"/>
      </ScrollViewer>
    </DockPanel>
  </Border>
</Window>
"@

function Set-PickLook($cb) {
    # colours of a game card or event-type chip, for on and off
    $info = $cb.DataContext
    if ($info.Kind -eq 'game') {
        if ($cb.IsChecked) {
            $cb.Background = New-Brush (Join-WidgetColor $info.Accent '#FFFFFFFF' 0.86)
            $cb.BorderBrush = New-Brush $info.Accent
            $info.Tick.Background = New-Brush $info.Accent; $info.Tick.BorderBrush = New-Brush $info.Accent
            $info.Mark.Visibility = 'Visible'
        } else {
            $cb.Background = New-Brush '#FFFFFFFF'; $cb.BorderBrush = New-Brush '#FFE2DFEC'
            $info.Tick.Background = New-Brush '#FFFFFFFF'; $info.Tick.BorderBrush = New-Brush '#FFCBC7DA'
            $info.Mark.Visibility = 'Collapsed'
        }
    } else {
        if ($cb.IsChecked) {
            $cb.Background = New-Brush '#FF4B3AA8'; $cb.BorderBrush = New-Brush '#FF4B3AA8'
            $info.Text.Foreground = New-Brush '#FFFFFFFF'; $info.Text.Text = "$([char]0x2713)  $($info.Label)"
        } else {
            $cb.Background = New-Brush '#FFFFFFFF'; $cb.BorderBrush = New-Brush '#FFD5D1E3'
            $info.Text.Foreground = New-Brush '#FF6A6880'; $info.Text.Text = $info.Label
        }
    }
}

function New-SetupHeading([string]$text, [string]$sub) {
    $p = New-Object System.Windows.Controls.StackPanel
    $p.Margin = New-Thick 0, 18, 0, 8
    [void]$p.Children.Add((New-Txt $text 15 '#FF2B2840' 'Bold'))
    if ($sub) { $s = New-Txt $sub 11.5 '#FF6A6880'; $s.Margin = New-Thick 0, 1, 0, 0; [void]$p.Children.Add($s) }
    return $p
}

function Update-SetupNote {
    $n = @($script:SetupGameBoxes | Where-Object { $_.IsChecked }).Count
    $script:SetupSave.IsEnabled = ($n -gt 0)
    $newOnes = @($script:SetupGameBoxes | Where-Object { $_.IsChecked -and ($script:Settings.Games -notcontains $_.DataContext.Id) }).Count
    $script:SetupNote.Text = if ($n -eq 0) { 'Pick at least one game.' }
        elseif ($newOnes -gt 0 -and -not $script:Settings.Feed) { "$n " + $(if ($n -eq 1) { 'game' } else { 'games' }) + ' picked. Events for newly picked games fill in at your next daily update.' }
        else { "$n " + $(if ($n -eq 1) { 'game' } else { 'games' }) + ' picked.' }
}

function Show-WidgetSetup([bool]$firstTime = $false) {
    $w = [Windows.Markup.XamlReader]::Parse($script:SetupXaml)
    $script:SetupWin = $w
    $body = $w.FindName('Body'); $save = $w.FindName('SaveBtn'); $cancel = $w.FindName('CancelBtn'); $note = $w.FindName('Note')
    $w.FindName('CloseGlyph').Text = [string][char]0x2715
    $pickStyle = $w.FindResource('Pick')
    if ($firstTime) { $w.FindName('HeadTitle').Text = 'Welcome! Choose what your widget shows' }

    # drag the window by its header; Esc closes
    $w.FindName('Header').Add_MouseLeftButtonDown({ param($s, $e) try { $script:SetupWin.DragMove() } catch { } })
    $w.FindName('CloseX').Add_MouseLeftButtonUp({ $script:SetupWin.DialogResult = $false })
    $w.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Escape') { $s.DialogResult = $false } })

    $gameBoxes = @(); $kindBoxes = @()
    $groups = @(
        @{ Id = 'Switch'; Title = 'On Nintendo Switch'; Sub = $null }
        @{ Id = 'Phone';  Title = 'On your phone';       Sub = $null }
        @{ Id = 'World';  Title = 'News & real-world events'; Sub = 'Tournaments and card releases, not tied to one game.' }
    )
    [void]$body.Children.Add((New-SetupHeading 'Games' 'Each game you pick gets its own column on the widget.'))
    foreach ($grp in $groups) {
        $label = New-Txt $grp.Title.ToUpperInvariant() 10.5 '#FF8A86A0' 'Bold'
        $label.Margin = New-Thick 2, 8, 0, 6
        [void]$body.Children.Add($label)
        if ($grp.Sub) { $gs = New-Txt $grp.Sub 11 '#FF8A86A0'; $gs.Margin = New-Thick 2, -4, 0, 6; [void]$body.Children.Add($gs) }
        $grid = New-Object System.Windows.Controls.Primitives.UniformGrid
        $grid.Columns = 2
        foreach ($c in @($script:Catalog | Where-Object { $_.Group -eq $grp.Id })) {
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.Style = $pickStyle
            $cb.Tag = New-Radius 12
            $cb.BorderThickness = New-Thick 1.5, 1.5, 1.5, 1.5
            $cb.Padding = New-Thick 12, 9, 12, 10
            $cb.Margin = New-Thick 0, 0, 8, 8
            # card: colour dot, name, what it tracks, round tick on the right
            $row = New-Object System.Windows.Controls.Grid
            foreach ($wdt in @('Auto', '*', 'Auto')) {
                $cd = New-Object System.Windows.Controls.ColumnDefinition
                $cd.Width = if ($wdt -eq '*') { New-Object System.Windows.GridLength 1, ([System.Windows.GridUnitType]::Star) } else { [System.Windows.GridLength]::Auto }
                $row.ColumnDefinitions.Add($cd)
            }
            $dot = New-Object System.Windows.Shapes.Ellipse
            $dot.Width = 12; $dot.Height = 12; $dot.Fill = New-Brush $c.Accent; $dot.Margin = New-Thick 0, 4, 10, 0; $dot.VerticalAlignment = 'Top'
            $texts = New-Object System.Windows.Controls.StackPanel
            [void]$texts.Children.Add((New-Txt $c.Name 13.5 '#FF23212F' 'SemiBold'))
            $sub = New-Txt $c.Tracks 11 '#FF6A6880'; $sub.Margin = New-Thick 0, 1, 0, 0
            [void]$texts.Children.Add($sub)
            $tick = New-Object System.Windows.Controls.Border
            $tick.Width = 22; $tick.Height = 22; $tick.CornerRadius = New-Radius 11; $tick.BorderThickness = New-Thick 1.5, 1.5, 1.5, 1.5
            $tick.Margin = New-Thick 10, 0, 0, 0; $tick.VerticalAlignment = 'Center'
            $mark = New-Shape 'M 5,10.5 L 8.7,14 L 15.5,6.8' '#00000000'
            $mark.Stroke = New-Brush '#FFFFFFFF'; $mark.StrokeThickness = 2.4
            $mark.StrokeStartLineCap = 'Round'; $mark.StrokeEndLineCap = 'Round'; $mark.StrokeLineJoin = 'Round'
            $tick.Child = $mark
            [System.Windows.Controls.Grid]::SetColumn($texts, 1); [System.Windows.Controls.Grid]::SetColumn($tick, 2)
            foreach ($x in @($dot, $texts, $tick)) { [void]$row.Children.Add($x) }
            $cb.Content = $row
            $cb.DataContext = [pscustomobject]@{ Kind = 'game'; Id = $c.Id; Accent = $c.Accent; Tick = $tick; Mark = $mark }
            [System.Windows.Automation.AutomationProperties]::SetName($cb, $c.Name)
            $cb.IsChecked = ($script:Settings.Games -contains $c.Id)
            Set-PickLook $cb
            [void]$grid.Children.Add($cb)
            $gameBoxes += $cb
        }
        [void]$body.Children.Add($grid)
    }

    [void]$body.Children.Add((New-SetupHeading 'Event types' 'Lit up = shown. Click one to hide that kind of event in every game.'))
    $wrap = New-Object System.Windows.Controls.WrapPanel
    foreach ($k in $script:Kinds) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Style = $pickStyle
        $cb.Tag = New-Radius 15
        $cb.BorderThickness = New-Thick 1.5, 1.5, 1.5, 1.5
        $cb.Padding = New-Thick 13, 5, 13, 6
        $cb.Margin = New-Thick 0, 0, 8, 8
        $t = New-Txt $k 12.5 '#FF6A6880' 'SemiBold'; $t.TextWrapping = 'NoWrap'
        $cb.Content = $t
        $cb.DataContext = [pscustomobject]@{ Kind = 'kind'; Id = $k; Label = $k; Text = $t }
        [System.Windows.Automation.AutomationProperties]::SetName($cb, "Show $k events")
        $cb.IsChecked = ($script:Settings.HiddenKinds -notcontains $k)
        Set-PickLook $cb
        [void]$wrap.Children.Add($cb)
        $kindBoxes += $cb
    }
    [void]$body.Children.Add($wrap)

    # footer note and Save button follow what's picked
    $script:SetupGameBoxes = $gameBoxes; $script:SetupSave = $save; $script:SetupNote = $note
    foreach ($cb in @($gameBoxes + $kindBoxes)) {
        $cb.Add_Click({ param($s, $e) Set-PickLook $s; Update-SetupNote })
    }
    Update-SetupNote

    $save.Add_Click({ $script:SetupWin.DialogResult = $true })
    $cancel.Add_Click({ $script:SetupWin.DialogResult = $false })

    # fit on short screens
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($w.Height -gt $wa.Height - 20) { $w.Height = $wa.Height - 20 }

    if ($env:POKEWIDGET_SETUPSNAPSHOT) {
        # test mode: save a picture of the setup window and close it
        $w.Add_ContentRendered({
            $w = $script:SetupWin
            $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$w.ActualWidth), ([int]$w.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($w.Content)
            $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
            $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $fs = [IO.File]::Create($env:POKEWIDGET_SETUPSNAPSHOT); $enc.Save($fs); $fs.Close()
            $w.DialogResult = $false
        })
    }

    $ok = $w.ShowDialog()
    if (-not $ok) { return $false }
    $script:Settings.Games = @($gameBoxes | Where-Object { $_.IsChecked } | ForEach-Object { $_.DataContext.Id })
    $script:Settings.HiddenKinds = @($kindBoxes | Where-Object { -not $_.IsChecked } | ForEach-Object { $_.DataContext.Id })
    Save-WidgetSettings
    return $true
}

$menu = New-Object System.Windows.Controls.ContextMenu
$miSetup = New-Object System.Windows.Controls.MenuItem; $miSetup.Header = 'Choose games & event types...'
$miSetup.FontWeight = [System.Windows.FontWeights]::SemiBold
$miSetup.Add_Click({ if (Show-WidgetSetup) { $script:Scroller.ScrollToTop(); Update-Widget } })
$miRefresh = New-Object System.Windows.Controls.MenuItem; $miRefresh.Header = 'Reload list'
$miRefresh.ToolTip = $(if ($script:Settings.Feed) { 'Downloads the latest shared event list (it also checks by itself every hour).' } else { 'Re-reads the saved event list.' })
$miRefresh.Add_Click({ Update-WidgetFeed $true; Update-Widget })
$miTop = New-Object System.Windows.Controls.MenuItem; $miTop.Header = 'Always on top'; $miTop.IsCheckable = $true; $miTop.IsChecked = $script:State.Topmost
$miTop.Add_Click({ param($s, $e) $script:State.Topmost = $s.IsChecked; Set-WidgetDesktopMode; Save-WidgetState })
$miOpen = New-Object System.Windows.Controls.MenuItem; $miOpen.Header = 'Open widget folder'
$miOpen.Add_Click({ Start-Process explorer.exe $script:Here })
$miClose = New-Object System.Windows.Controls.MenuItem; $miClose.Header = 'Close widget'
$miClose.Add_Click({ $script:Win.Close() })
$miReset = New-Object System.Windows.Controls.MenuItem; $miReset.Header = 'Reset size'
$miReset.Add_Click({ $script:State.UserHeight = $null; $script:Win.Width = 900; Update-WidgetHeight; Save-WidgetState })
$miFit = New-Object System.Windows.Controls.MenuItem; $miFit.Header = 'Fit height to events'
$miFit.ToolTip = 'Go back to a height that fits your events automatically (up to 6 per game).'
$miFit.Add_Click({ $script:State.UserHeight = $null; Update-WidgetHeight; Save-WidgetState })
# "Hidden events" submenu: bring back one event, or all of them
$script:MiUnhide = New-Object System.Windows.Controls.MenuItem; $script:MiUnhide.Header = 'Hidden events'
$script:UnhideOne = { param($s, $e) $script:State.Hidden.Remove([string]$s.Tag); Save-WidgetState; Update-Widget }
$script:UnhideAll = { param($s, $e) $script:State.Hidden.Clear(); Save-WidgetState; Update-Widget }
$menu.Add_Opened({
    $script:MiUnhide.Items.Clear()
    $n = $script:State.Hidden.Count
    if ($n -eq 0) {
        $script:MiUnhide.Header = 'Hidden events (none)'; $script:MiUnhide.IsEnabled = $false
        return
    }
    $script:MiUnhide.Header = "Hidden events ($n)"; $script:MiUnhide.IsEnabled = $true
    foreach ($k in @($script:State.Hidden.Keys)) {
        $label = if ($script:Titles[$k]) { $script:Titles[$k] } else { [string]$script:State.Hidden[$k] }
        if ($label -match '^\d{4}-\d\d-\d\dT') { $label = $k.Split('|')[-1] }   # older entries stored a time
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = "Show $label"; $mi.Tag = $k
        $mi.Add_Click($script:UnhideOne)
        [void]$script:MiUnhide.Items.Add($mi)
    }
    [void]$script:MiUnhide.Items.Add((New-Object System.Windows.Controls.Separator))
    $all = New-Object System.Windows.Controls.MenuItem; $all.Header = 'Show all hidden events'
    $all.Add_Click($script:UnhideAll)
    [void]$script:MiUnhide.Items.Add($all)
})
$menu.Add_Opened({ $miFit.IsEnabled = [bool]$script:State.UserHeight })
foreach ($m in @($miSetup, $miRefresh, $script:MiUnhide, $miTop, $miFit, $miReset, $miOpen)) { [void]$menu.Items.Add($m) }
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$menu.Items.Add($miClose)
$script:Frame.ContextMenu = $menu

# ---------- shared feed ----------
# Downloads the shared event list in the background (the widget never freezes waiting for the internet)
# and saves it as events.json, which the timer below notices and redraws. A broken or older download
# never replaces a good list, so being offline just keeps what you have.
$script:FeedBusy = $false
$script:LastFeedTry = [DateTime]::MinValue

function Update-WidgetFeed([bool]$force = $false) {
    if (-not $script:Settings.Feed -or $script:FeedBusy -or -not $script:Settings.FeedUrl) { return }
    if (-not $force -and ([DateTime]::Now - $script:LastFeedTry).TotalMinutes -lt 60) { return }
    $script:LastFeedTry = [DateTime]::Now
    $script:FeedBusy = $true
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [Text.Encoding]::UTF8
        $wc.Headers['User-Agent'] = 'my_widgets-pokemon-events'
        # started on the widget's own thread, so the finished download comes back on it too
        $wc.Add_DownloadStringCompleted({ param($s, $e) Complete-WidgetFeed $e; $s.Dispose() })
        $wc.DownloadStringAsync([Uri]$script:Settings.FeedUrl)
    } catch { $script:FeedBusy = $false }
}

function Complete-WidgetFeed($e) {
    $script:FeedBusy = $false
    if ($e.Cancelled -or $e.Error) { return }   # offline or not published yet: keep the list we have
    try {
        $text = [string]$e.Result
        $feed = $text | ConvertFrom-Json
        if (-not $feed.games -or -not $feed.updated) { return }
        $newAt = ConvertTo-WidgetDate $feed.updated
        if (Test-Path $script:EventsPath) {
            try {
                $old = Get-Content $script:EventsPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $oldAt = ConvertTo-WidgetDate $old.updated
                if ($oldAt -and $newAt -le $oldAt) { return }   # what we have is as new or newer
            } catch { }
        }
        $tmp = "$script:EventsPath.part"
        [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding $false))
        Move-Item $tmp $script:EventsPath -Force
    } catch { }
}

# re-render every minute (countdowns) and right away when events.json changes
$script:LastWrite = $null
$script:LastMinute = -1
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(20)
$timer.Add_Tick({
    Update-WidgetFeed   # does nothing until an hour has passed since the last check
    try {
        $w = (Get-Item $script:EventsPath -ErrorAction Stop).LastWriteTimeUtc
        $m = [DateTime]::Now.Minute
        # countdowns tick once a minute, but not while your mouse is on the widget (so hover and scroll stay put);
        # a changed event list always redraws
        if ($w -ne $script:LastWrite -or ($m -ne $script:LastMinute -and -not $script:Win.IsMouseOver)) {
            $script:LastWrite = $w; $script:LastMinute = $m
            Update-Widget
        }
    } catch { }
})

$script:Win.Add_Closing({ $script:State.Left = $script:Win.Left; $script:State.Top = $script:Win.Top; Save-WidgetState })
$script:Win.Add_ContentRendered({ Update-WidgetFeed })

# first time: show the setup window before the widget appears. Closing it keeps the two original games.
if ($script:NeedsSetup -and -not $env:POKEWIDGET_SNAPSHOT -and -not $env:POKEWIDGET_SETUPSNAPSHOT) {
    if (-not (Show-WidgetSetup $true)) { Save-WidgetSettings }
}
if ($env:POKEWIDGET_SETUPSNAPSHOT) { [void](Show-WidgetSetup $true); $script:Mutex.ReleaseMutex(); exit }

try { $script:LastWrite = (Get-Item $script:EventsPath -ErrorAction Stop).LastWriteTimeUtc } catch { }   # no list yet on a fresh install
$script:LastMinute = [DateTime]::Now.Minute
Update-Widget

function Find-WidgetHideButtons($node) {
    # walks the visual tree for the hide (x) buttons; used by test mode
    $out = @()
    if ($node -is [System.Windows.Controls.Border] -and $node.Tag -is [string] -and $node.Tag -like '*|*') { $out += $node }
    $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($node)
    for ($i = 0; $i -lt $n; $i++) { $out += @(Find-WidgetHideButtons ([System.Windows.Media.VisualTreeHelper]::GetChild($node, $i))) }
    return $out
}

# test mode: save a picture of the widget and quit
if ($env:POKEWIDGET_SNAPSHOT) {
    $script:Win.Show(); $script:Win.UpdateLayout()
    # check that a click deep inside the scroll area reaches the drag handler
    $cell0 = $script:Cells[0]
    $sec0 = $cell0.Children[$cell0.Children.Count - 1]
    $target = $sec0.Children[$sec0.Children.Count - 1].Children[2]
    $args2 = New-Object System.Windows.Input.MouseButtonEventArgs ([System.Windows.Input.Mouse]::PrimaryDevice), 0, ([System.Windows.Input.MouseButton]::Left)
    $args2.RoutedEvent = [System.Windows.Input.Mouse]::MouseDownEvent
    $target.RaiseEvent($args2)
    Write-Output "drag handler reached: $script:DragTried"
    if ($env:POKEWIDGET_TESTHIDE) {
        # pretend the user clicked the x on this event, e.g. "legends-za|prepar1ng-items"
        $found = $null
        foreach ($b in (Find-WidgetHideButtons $script:List)) { if ($b.Tag -eq $env:POKEWIDGET_TESTHIDE) { $found = $b } }
        if ($found) {
            $ev2 = New-Object System.Windows.Input.MouseButtonEventArgs ([System.Windows.Input.Mouse]::PrimaryDevice), 0, ([System.Windows.Input.MouseButton]::Left)
            $ev2.RoutedEvent = [System.Windows.Input.Mouse]::MouseDownEvent
            $found.RaiseEvent($ev2)
        }
        Write-Output ("hide button found: {0}; hidden now: {1}" -f [bool]$found, ($script:State.Hidden.Keys -join ', '))
        $script:Win.UpdateLayout()
    }
    if ($env:POKEWIDGET_TESTSIZE) {
        # pretend the user dragged the widget to this size, e.g. "520x1100"
        $wh = $env:POKEWIDGET_TESTSIZE.Split('x')
        $script:Win.Width = [double]$wh[0]
        if ([double]$wh[1] -gt 0) { $script:Win.Height = [double]$wh[1] }   # 0 = leave the height automatic
        $script:Win.UpdateLayout(); Update-WidgetLayout; $script:Win.UpdateLayout()
    }
    Update-WidgetHeight; $script:Win.UpdateLayout()
    Write-Output ("size: {0} x {1}, layout: {2}, content height: {3:N0}, visible height: {4:N0}" -f $script:Win.ActualWidth, $script:Win.ActualHeight,
        ('{0} col x {1} row, chosen height {2}' -f $script:LayoutCols, $script:LayoutRows, $script:State.UserHeight), $script:Scroller.ExtentHeight, $script:Scroller.ViewportHeight)
    $w = [int]$script:Win.ActualWidth; $h = [int]$script:Win.ActualHeight
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($script:Win.Content)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($env:POKEWIDGET_SNAPSHOT); $enc.Save($fs); $fs.Close()
    $script:Win.Close(); $script:Mutex.ReleaseMutex(); exit
}

$timer.Start()
[void]$script:Win.ShowDialog()
$script:Mutex.ReleaseMutex()
