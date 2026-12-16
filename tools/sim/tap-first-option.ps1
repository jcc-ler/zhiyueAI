# ZhiYue AI - tap the first answer option on the placement/practice question card
#
# Used for automated smoke walks when the option text is not known in advance.
# It dumps the UI tree, filters by vertical position, and taps the top-most
# option row on the lower half of the screen.
#
# ASCII-only: Windows PowerShell 5.1 reads BOM-less .ps1 as ANSI.

param(
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
  [int]$MinY = 1380,
  [int]$MaxY = 2450
)

$ErrorActionPreference = 'Stop'

& $Hdc -t $Device shell "uitest dumpLayout -p /data/local/tmp/layout.json" | Out-Null
$b64 = & $Hdc -t $Device shell "base64 /data/local/tmp/layout.json"
$joined = ($b64 -join '') -replace '[^A-Za-z0-9+/=]', ''
if ($joined.Length -eq 0) {
  Write-Output 'EMPTY_LAYOUT'
  exit 3
}
$json = ([System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($joined))) | ConvertFrom-Json

function Collect($node, $acc) {
  if ($null -ne $node.attributes) { $acc += $node }
  if ($null -ne $node.children) {
    foreach ($child in $node.children) { $acc = Collect $child $acc }
  }
  return $acc
}

$candidates = @()
foreach ($node in (Collect $json @())) {
  $a = $node.attributes
  if ($null -eq $a -or $null -eq $a.text) { continue }
  $text = [string]$a.text
  if ($text.Length -le 1) { continue }
  if ($a.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
  $y1 = [int]$Matches[2]
  $y2 = [int]$Matches[4]
  if ($y1 -lt $MinY -or $y1 -gt $MaxY) { continue }
  $cx = [int](([int]$Matches[1] + [int]$Matches[3]) / 2)
  $cy = [int](($y1 + $y2) / 2)
  $candidates += [pscustomobject]@{ Text = $text; X = $cx; Y = $cy; Top = $y1 }
}

if ($candidates.Count -eq 0) {
  Write-Output 'NO_OPTION_FOUND'
  exit 2
}

$target = $candidates | Sort-Object Top, X | Select-Object -First 1
& $Hdc -t $Device shell "uinput -T -c $($target.X) $($target.Y)" | Out-Null
Write-Output ("TAP_OPTION: {0} @ ({1},{2})" -f $target.Text, $target.X, $target.Y)
