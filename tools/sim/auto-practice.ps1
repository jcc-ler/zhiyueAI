# 知跃 AI - 自动完成一轮智能练习（演示/回归用）
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\sim\auto-practice.ps1 -Device 127.0.0.1:5555
#
# 作用：在模拟器上依次点选每道题的第一个选项，点"下一题"，
# 走完一整轮后截图收尾页（练习前后掌握度变化）。
# 说明：本脚本只做 UI 点击，不修改任何代码或数据。

param(
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
  [string]$OutDir = 'D:\zhiyueAI2\docs\screenshots',
  [int]$Rounds = 6
)

$ErrorActionPreference = 'Stop'
$layoutPath = Join-Path $OutDir 'layout.json'

function Invoke-Hdc([string[]]$Arguments) {
  & $Hdc -t $Device @Arguments
}

function Get-Layout {
  Invoke-Hdc @('shell', 'uitest', 'dumpLayout', '-p', '/data/local/tmp/layout.json') | Out-Null
  Invoke-Hdc @('file', 'recv', '/data/local/tmp/layout.json', $layoutPath) | Out-Null
  $raw = Get-Content -LiteralPath $layoutPath -Raw -Encoding UTF8
  return $raw | ConvertFrom-Json
}

function Get-Nodes($node, $acc = @()) {
  if ($null -ne $node.attributes) { $acc += $node }
  if ($null -ne $node.children) {
    foreach ($child in $node.children) { $acc = Get-Nodes $child $acc }
  }
  return $acc
}

function ConvertFrom-Bounds([string]$bounds) {
  if ($bounds -match '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') {
    $x1 = [int]$Matches[1]; $y1 = [int]$Matches[2]
    $x2 = [int]$Matches[3]; $y2 = [int]$Matches[4]
    return @{ X = [int](($x1 + $x2) / 2); Y = [int](($y1 + $y2) / 2) }
  }
  return $null
}

function Tap-Point([int]$x, [int]$y) {
  Invoke-Hdc @('shell', 'uinput', '-T', '-c', "$x", "$y") | Out-Null
}

function Swipe-Up {
  Invoke-Hdc @('shell', 'uinput', '-T', '-m', '640', '2200', '640', '1500', '300') | Out-Null
}

function Screenshot([string]$name) {
  $remote = "/data/local/tmp/$name.jpeg"
  $local = Join-Path $OutDir "$name.jpeg"
  Invoke-Hdc @('shell', 'snapshot_display', '-f', $remote) | Out-Null
  Invoke-Hdc @('file', 'recv', $remote, $local) | Out-Null
  Write-Output "screenshot: $local"
}

Write-Output "开始自动练习，共 $Rounds 轮"

for ($round = 1; $round -le $Rounds; $round++) {
  $layout = Get-Layout
  $nodes = Get-Nodes $layout

  # 选第一个选项：取得 A 选项文字节点（位于题目卡片内，y > 800）
  $optionNode = $null
  foreach ($node in $nodes) {
    $attr = $node.attributes
    if ($attr.type -eq 'Text' -and $attr.text -eq 'A') {
      $point = ConvertFrom-Bounds $attr.bounds
      if ($null -ne $point -and $point.Y -gt 800) { $optionNode = $point; break }
    }
  }

  if ($null -eq $optionNode) {
    Write-Output "第 $round 轮：未找到选项 A，可能已到收尾页，提前结束"
    break
  }

  Tap-Point $optionNode.X $optionNode.Y
  Start-Sleep -Milliseconds 900
  Swipe-Up
  Start-Sleep -Milliseconds 600

  $layout = Get-Layout
  $nodes = Get-Nodes $layout
  $nextNode = $null
  foreach ($node in $nodes) {
    $attr = $node.attributes
    if ($attr.text -eq '下一题' -or $attr.text -eq '查看本轮结果') {
      $point = ConvertFrom-Bounds $attr.bounds
      if ($null -ne $point -and $point.Y -gt 0 -and $point.Y -lt 2832) {
        $nextNode = $point
        break
      }
    }
  }

  if ($null -eq $nextNode) {
    Write-Output "第 $round 轮：未找到下一题按钮"
    break
  }

  Tap-Point $nextNode.X $nextNode.Y
  Start-Sleep -Milliseconds 1300
  Write-Output "第 $round 轮完成"
}

Start-Sleep -Seconds 1
Screenshot 'practice_finish'
Write-Output '完成'
