# ZhiYue AI - tap a control by its text (base64 transport)
#
# Why this variant exists: on some emulator/hdc combinations `hdc file recv`
# stalls, so the original tap-text.ps1 cannot fetch layout.json. This script
# dumps the layout on device, streams it back as base64 through `hdc shell`,
# then taps the center of the first matching visible control.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools\sim\tap-text-b64.ps1 -Text "开始诊断"
#   powershell -ExecutionPolicy Bypass -File tools\sim\tap-text-b64.ps1 -Text "下一题" -Contains
#
# ASCII-only on purpose: Windows PowerShell 5.1 reads .ps1 as ANSI when there
# is no BOM, and Chinese comments would break parsing.

param(
  [Parameter(Mandatory = $true)][string]$Text,
  [switch]$Contains,
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
)

$ErrorActionPreference = 'Stop'

& $Hdc -t $Device shell "uitest dumpLayout -p /data/local/tmp/layout.json" | Out-Null
$b64 = & $Hdc -t $Device shell "base64 /data/local/tmp/layout.json"
$joined = ($b64 -join '') -replace '[^A-Za-z0-9+/=]', ''
if ($joined.Length -eq 0) {
  Write-Output 'EMPTY_LAYOUT'
  exit 3
}
$textJson = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($joined))
$json = $textJson | ConvertFrom-Json

function Collect($node, $acc) {
  if ($null -ne $node.attributes) { $acc += $node }
  if ($null -ne $node.children) {
    foreach ($child in $node.children) { $acc = Collect $child $acc }
  }
  return $acc
}

$nodes = Collect $json @()
$target = $null
foreach ($node in $nodes) {
  $attr = $node.attributes
  if ($null -eq $attr -or $null -eq $attr.text -or $attr.text -eq '') { continue }
  $matched = if ($Contains) { $attr.text -like "*$Text*" } else { $attr.text -eq $Text }
  if (-not $matched) { continue }
  if ($attr.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
  $x1 = [int]$Matches[1]; $y1 = [int]$Matches[2]
  $x2 = [int]$Matches[3]; $y2 = [int]$Matches[4]
  $cx = [int](($x1 + $x2) / 2)
  $cy = [int](($y1 + $y2) / 2)
  if ($cx -lt 0 -or $cx -gt 1280 -or $cy -lt 0 -or $cy -gt 2832) { continue }
  $target = @{ X = $cx; Y = $cy; Text = $attr.text }
  break
}

if ($null -eq $target) {
  Write-Output "NOT_FOUND: $Text"
  exit 2
}

& $Hdc -t $Device shell "uinput -T -c $($target.X) $($target.Y)" | Out-Null
Write-Output ("TAP: {0} @ ({1},{2})" -f $target.Text, $target.X, $target.Y)
