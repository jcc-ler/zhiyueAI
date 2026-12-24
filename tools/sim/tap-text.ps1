# 知跃 AI - 按文字点击设备控件
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\sim\tap-text.ps1 -Text "查看"
#   powershell -ExecutionPolicy Bypass -File tools\sim\tap-text.ps1 -Text "错题本" -Contains
#
# 作用：dump 当前界面 UI 树 → 找到匹配的可见控件 → 点击其中心。
# 相比写死坐标，页面滚动/布局变化时依然可靠。

param(
  [Parameter(Mandatory = $true)][string]$Text,
  [switch]$Contains,
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
  [string]$WorkDir = 'D:\zhiyueAI2_pro\docs\screenshots'
)

$ErrorActionPreference = 'Stop'
$layoutPath = Join-Path $WorkDir 'layout.json'

& $Hdc -t $Device shell uitest dumpLayout -p /data/local/tmp/layout.json | Out-Null
& $Hdc -t $Device file recv /data/local/tmp/layout.json $layoutPath | Out-Null
$json = (Get-Content -LiteralPath $layoutPath -Raw -Encoding UTF8) | ConvertFrom-Json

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
  # 只点屏幕内的控件
  if ($cx -lt 0 -or $cx -gt 1280 -or $cy -lt 0 -or $cy -gt 2832) { continue }
  $target = @{ X = $cx; Y = $cy; Text = $attr.text }
  break
}

if ($null -eq $target) {
  Write-Output "NOT_FOUND: $Text"
  exit 2
}

& $Hdc -t $Device shell uinput -T -c $target.X $target.Y | Out-Null
Write-Output ("TAP: {0} @ ({1},{2})" -f $target.Text, $target.X, $target.Y)
