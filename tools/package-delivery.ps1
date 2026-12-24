# 知跃 AI - 交付包打包（P0-02）
#
# 用法（工程根目录）：
#   powershell -ExecutionPolicy Bypass -File tools\package-delivery.ps1
#   powershell -ExecutionPolicy Bypass -File tools\package-delivery.ps1 -Version v1.1.0
#
# 做三件事：
#   1) 把工程复制到 dist\staging（排除构建产物、本机配置、签名文件）；
#   2) 用不含秘密的 build-profile.template.json5 覆盖 build-profile.json5；
#   3) 对 staging 跑严格凭据扫描（WARN 也算不通过），再压成 ZIP。
#
# 结论：交付包里只有脱敏构建配置与文档，没有本机口令、私钥路径和机器绝对路径。

param(
  [string]$Version = (Get-Date -Format 'yyyyMMdd'),
  [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'

$distRoot = Join-Path $Root 'dist'
$staging = Join-Path ([System.IO.Path]::GetTempPath()) 'zhiyueAI-delivery-staging'
$zipPath = Join-Path $distRoot ("zhiyueAI-delivery-{0}.zip" -f $Version)

# 不进入交付包的内容（相对路径片段）
$excludeDirs = @(
  'oh_modules', 'node_modules', 'build', '.git', '.hvigor', '.idea', '.sim-cache',
  '.sim-cache-answer', '.appanalyzer', 'dist', '.cxx', 'sign', 'signing',
  '.preview', '_submission', 'release'
)
$excludeFiles = @(
  'build-profile.json5',
  'build-profile.local.json5',
  'local.properties',
  'tools\llm\config.json',
  'docs\screenshots\layout.json'
)
$excludeExt = @('.p12', '.p7b', '.cer', '.pem', '.jks', '.hap', '.log')

Write-Host '=== [1/3] 准备 staging 目录 ===' -ForegroundColor Cyan
if (Test-Path $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
New-Item -ItemType Directory -Path $staging -Force | Out-Null

$files = Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object {
  $relative = $_.FullName.Substring($Root.Length).TrimStart('\')
  foreach ($dir in $excludeDirs) {
    if ($relative -like "$dir\*" -or $relative -like "*\$dir\*") { return $false }
  }
  foreach ($file in $excludeFiles) {
    if ($relative -eq $file) { return $false }
  }
  if ($excludeExt -contains $_.Extension.ToLower()) { return $false }
  if ($_.Name -eq '.gitignore') { return $true }
  return $true
}

$copied = 0
foreach ($file in $files) {
  $relative = $file.FullName.Substring($Root.Length).TrimStart('\')
  $target = Join-Path $staging $relative
  $dir = Split-Path -Parent $target
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  Copy-Item -LiteralPath $file.FullName -Destination $target -Force
  $copied++
}
Write-Host ("复制 {0} 个文件" -f $copied)

Write-Host '=== [2/3] 放置脱敏构建配置 ===' -ForegroundColor Cyan
$template = Join-Path $Root 'build-profile.template.json5'
if (-not (Test-Path $template)) { throw "缺少脱敏构建配置模板：$template" }
Copy-Item -LiteralPath $template -Destination (Join-Path $staging 'build-profile.json5') -Force
Write-Host 'build-profile.json5 = 脱敏模板（无签名材料/口令）'

Write-Host '=== [3/3] 严格凭据扫描 + 打包 ===' -ForegroundColor Cyan
& (Join-Path $PSScriptRoot 'secret-scan.ps1') -Root $staging -FailOnWarn
if ($LASTEXITCODE -ne 0) {
  throw "交付包凭据扫描未通过（退出码 $LASTEXITCODE），已中止打包"
}

if (-not (Test-Path $distRoot)) { New-Item -ItemType Directory -Path $distRoot -Force | Out-Null }
if (Test-Path $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zipPath -CompressionLevel Optimal
$zip = Get-Item $zipPath

Write-Host ''
Write-Host '交付包已生成：' -ForegroundColor Green
Write-Host ("  路径：{0}" -f $zip.FullName)
Write-Host ("  大小：{0:N0} 字节" -f $zip.Length)
Write-Host '提示：解压后按 docs\安全与签名配置说明.md 在 DevEco 中重新生成调试签名即可构建。'
