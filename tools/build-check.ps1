# 知跃 AI - 构建 + 算法自检
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\build-check.ps1
#   powershell -ExecutionPolicy Bypass -File tools\build-check.ps1 -SkipSim
#
# 流程：
#   1) 用 Node 加载真实算法源码，跑 97 项自检 + 模块/题库校验（失败则中止，不浪费时间构建）
#   2) 调 hvigor 构建签名 HAP
#   3) 打印产物路径与大小
#
# 说明：本脚本只读源码、写构建产物，不修改任何学习数据。

param(
  [switch]$SkipSim,
  [switch]$AllowUnsigned,
  [string]$DevEcoHome = 'D:\Dev code\DevEco Studio'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $projectRoot

$node = Join-Path $DevEcoHome 'tools\node\node.exe'
$hvigor = Join-Path $DevEcoHome 'tools\hvigor\bin\hvigorw.js'
$jbr = Join-Path $DevEcoHome 'jbr'

if (-not (Test-Path $node)) { throw "找不到 Node：$node" }
if (-not (Test-Path $hvigor)) { throw "找不到 hvigor：$hvigor" }

# P2-08：自检脚本用 Node 原生 TypeScript 类型擦除运行，需要 Node >= 22。
# 固定检查并在版本不足时给出明确提示，避免换机后报一堆莫名其妙的语法错误。
$nodeVersion = (& $node --version).Trim()
$major = 0
try {
  $major = [int]($nodeVersion.TrimStart('v').Split('.')[0])
} catch {
  $major = 0
}
if ($major -lt 22) {
  throw "Node 版本过低（$nodeVersion）：tools\sim 自检需要 Node >= 22（原生 TS 类型擦除），请安装对应 Node 或升级 DevEco Studio"
}
Write-Host "Node 版本：$nodeVersion" -ForegroundColor DarkGray

if (-not $SkipSim) {
  Write-Host '=== [1/2] 算法自检 ===' -ForegroundColor Cyan
 & $node --experimental-strip-types 'tools\sim\run-sim.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "算法自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  & $node --experimental-strip-types 'tools\sim\run-modules.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "模块题库自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  & $node --experimental-strip-types 'tools\sim\run-import-check.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "自定义题库自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  Write-Host '=== [1/2] 答题提交链自检（P0-01）===' -ForegroundColor Cyan
  & $node --experimental-strip-types 'tools\sim\run-answer-chain.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "答题提交链自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  Write-Host '=== [1/2] 数据迁移 / 内容包自检（P1-04 + P1-05）===' -ForegroundColor Cyan
  & $node --experimental-strip-types 'tools\sim\run-data-pipeline.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "数据迁移 / 内容包自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  Write-Host '=== [1/2] 知识检索召回评测（P1-04）===' -ForegroundColor Cyan
  & $node --experimental-strip-types 'tools\sim\run-retrieval-eval.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "检索召回评测未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  Write-Host '=== [1/2] Agent 编排自检 ===' -ForegroundColor Cyan
  & $node --experimental-strip-types 'tools\sim\run-agent.mjs'
  if ($LASTEXITCODE -ne 0) {
    throw "Agent 编排自检未通过（退出码 $LASTEXITCODE），已中止构建"
  }
  Write-Host '算法 / 模块 / 题库 / 提交链 / 数据管线 / 检索 / Agent 自检通过' -ForegroundColor Green
} else {
  Write-Host '=== [1/2] 已跳过算法自检 ===' -ForegroundColor Yellow
}

Write-Host '=== [2/2] 构建 HAP ===' -ForegroundColor Cyan
$env:DEVECO_SDK_HOME = Join-Path $DevEcoHome 'sdk'
$env:NODE_HOME = Join-Path $DevEcoHome 'tools\node'
$env:JAVA_HOME = $jbr
$env:Path = "$jbr\bin;$env:Path"

# 本机签名配置：build-profile.local.json5 不入库，也不含在被忽略的交付脚本里。
# 构建前临时覆盖，结束后（无论成功与否）恢复被跟踪的 build-profile.json5。
$profile = Join-Path $projectRoot 'build-profile.json5'
$localProfile = Join-Path $projectRoot 'build-profile.local.json5'
$profileBackup = $null

if (-not (Test-Path $profile)) {
  throw "缺少根构建配置 $profile。请使用 Git 中已跟踪的 build-profile.json5；首次自建工程时从 build-profile.template.json5 复制并去掉签名段。"
}

$hasSigning = $false

if (Test-Path $localProfile) {
  Write-Host '检测到 build-profile.local.json5，临时使用本机签名配置构建' -ForegroundColor DarkGray

  $profileBackup = [System.IO.File]::ReadAllText(
    $profile,
    [System.Text.Encoding]::UTF8
  )

  Copy-Item -LiteralPath $localProfile -Destination $profile -Force
  $hasSigning = $true
}


if (-not $hasSigning -and -not $AllowUnsigned) {
  throw "未发现签名配置。请用 DevEco Studio 生成签名，或创建被忽略的 build-profile.local.json5；仅需未签名产物时加 -AllowUnsigned。"
}

try {
  & $node $hvigor --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
  if ($LASTEXITCODE -ne 0) { throw "构建失败（退出码 $LASTEXITCODE）" }
} finally {
  if ($null -ne $profileBackup) {
    [System.IO.File]::WriteAllText($profile, $profileBackup, (New-Object System.Text.UTF8Encoding($false)))
  }
}

$hap = Join-Path $projectRoot 'entry\build\default\outputs\default\entry-default-signed.hap'
if (Test-Path $hap) {
  $item = Get-Item $hap
  Write-Host ''
  Write-Host '构建成功' -ForegroundColor Green
  Write-Host ("产物：{0}" -f $item.FullName)
  Write-Host ("大小：{0:N0} 字节　时间：{1}" -f $item.Length, $item.LastWriteTime)
} else {
  Write-Host '构建完成，但未找到签名 HAP' -ForegroundColor Yellow
}
