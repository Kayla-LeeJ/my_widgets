# Checks the shared event list before the daily workflow commits it. Works locally too:
#   powershell -ExecutionPolicy Bypass -File .\PokemonEvents\Test-Feed.ps1
# The game ids and event types come from widget.ps1, so the two can't drift apart.
# Exits with 1 (and lists every problem) when something is wrong, so a broken list is never published.

# Write-Host is on purpose: the output is read by a person (and GitHub's ::error annotations)
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
param([string]$Path = [IO.Path]::Combine($PSScriptRoot, 'feed', 'events.json'))
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture

$widget = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'widget.ps1'))
$gameIds = @([regex]::Matches($widget, "@\{ Id = '([a-z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value })
$kindsLine = [regex]::Match($widget, '(?m)^\$script:Kinds = @\((.*)\)').Groups[1].Value
$kinds = @([regex]::Matches($kindsLine, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
if ($gameIds.Count -eq 0 -or $kinds.Count -eq 0) { throw "Couldn't read the game list or event types from widget.ps1" }

$problems = New-Object System.Collections.Generic.List[string]
function Test-Date($value, [string]$where, [bool]$allowNull) {
	if ($null -eq $value -or [string]$value -eq '') {
		if (-not $allowNull) { $problems.Add("${where}: missing") }
		return
	}
	$d = [DateTimeOffset]::MinValue
	if (-not [DateTimeOffset]::TryParse([string]$value, $inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { $problems.Add("${where}: '$value' is not a date") }
}

try { $feed = [IO.File]::ReadAllText($Path) | ConvertFrom-Json }
catch { Write-Host "::error file=$Path::Not valid JSON: $($_.Exception.Message)"; exit 1 }

Test-Date $feed.updated 'updated' $false
$events = 0
$seen = @{}
foreach ($g in @($feed.games)) {
	$gid = [string]$g.id
	if ($gameIds -notcontains $gid) { $problems.Add("game '$gid' is not in widget.ps1's catalog") }
	if ($seen[$gid]) { $problems.Add("game '$gid' is listed twice") }
	$seen[$gid] = $true
	if (-not $g.name) { $problems.Add("${gid}: no name") }
	$ids = @{}
	foreach ($e in @($g.events)) {
		$events++
		$where = "$gid/$($e.id)"
		if (-not $e.id) { $problems.Add("${gid}: an event has no id ('$($e.title)')") }
		elseif ($ids[[string]$e.id]) { $problems.Add("${where}: id used twice") }
		$ids[[string]$e.id] = $true
		if (-not $e.title) { $problems.Add("${where}: no title") }
		if ($kinds -notcontains [string]$e.kind) { $problems.Add("${where}: kind '$($e.kind)' is not one of: $($kinds -join ', ')") }
		Test-Date $e.start "$where start" $false
		Test-Date $e.end "$where end" $true
		if ($null -ne $e.pokemon -and -not ([string]$e.pokemon -match '^\d+$')) { $problems.Add("${where}: pokemon '$($e.pokemon)' is not a number") }
	}
}
foreach ($id in $gameIds) { if (-not $seen[$id]) { $problems.Add("game '$id' is missing (every catalog game needs an entry, even with no events)") } }

if ($problems.Count -gt 0) {
	foreach ($p in $problems) { Write-Host "::error file=$Path::$p" }
	Write-Host "$($problems.Count) problem(s) in $Path"
	exit 1
}
Write-Host "OK: $(@($feed.games).Count) games, $events events, updated $($feed.updated)"
