# 知跃 AI - 凭据与敏感信息扫描（P0-02）
#
# 用法（工程根目录）：
#   powershell -ExecutionPolicy Bypass -File tools\secret-scan.ps1
#   powershell -ExecutionPolicy Bypass -File tools\secret-scan.ps1 -All   # 连构建产物一起扫
#
# 判定：
#   HIGH  明文密钥/口令/私钥，必须清除或轮换
#   WARN  DevEco 加密后的签名口令、机器绝对路径：不进交付包即可，但要在执行记录里说明
#   INFO  签名文件路径等提示性信息
#
# 退出码：发现 HIGH 时为 1，否则为 0（可直接接入 CI / build-check）。

param(
  [switch]$All,
  [switch]$FailOnWarn,
  [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'

$skipDirs = @(
  'oh_modules', 'node_modules', 'build', '.git', '.sim-cache', '.sim-cache-answer',
  '.hvigor', '.idea', '.appanalyzer', '.cxx'
)
if (-not $All) {
  $skipDirs += @('entry\build', 'AppScope\build')
}

# 只扫文本类文件
$textExtensions = @(
  '.ets', '.ts', '.js', '.mjs', '.json', '.json5', '.properties', '.md', '.txt',
  '.ps1', '.sh', '.yml', '.yaml', '.xml', '.pro', '.cfg', '.ini', '.py', '.gitignore'
)

$files = Get-ChildItem -LiteralPath $Root -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
  $path = $_.FullName
  $skip = $false
  foreach ($dir in $skipDirs) {
    if ($path -like "*\$dir\*") { $skip = $true; break }
  }
  if ($skip) { return $false }
  if ($_.Length -gt 2MB) { return $false }
  return ($textExtensions -contains $_.Extension.ToLower() -or $_.Name -eq '.gitignore')
}

$findings = New-Object System.Collections.Generic.List[object]

function Add-Finding {
  param([string]$Level, [string]$Kind, [string]$File, [int]$Line, [string]$Snippet)
  $findings.Add([pscustomobject]@{
    Level   = $Level
    Kind    = $Kind
    File    = $File
    Line    = $Line
    Snippet = $Snippet
  })
}

# DevEco 生成的加密口令是 0000 + 60~70 位十六进制，不是明文
$encryptedBlob = '^[''"]?0000[0-9a-fA-F]{56,}[''"]?$'

foreach ($file in $files) {
  $relative = $file.FullName.Substring($Root.Length).TrimStart('\')
  $lineNumber = 0
  foreach ($line in Get-Content -LiteralPath $file.FullName -Encoding UTF8 -ErrorAction SilentlyContinue) {
    $lineNumber++
    $trimmed = $line.Trim()
    if ($trimmed.Length -eq 0) { continue }

    if ($line -match 'BEGIN [A-Z ]*PRIVATE KEY') {
      Add-Finding 'HIGH' '私钥内容' $relative $lineNumber '-----BEGIN ... PRIVATE KEY-----'
      continue
    }

    if ($line -match '(?i)\b(sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16})\b') {
      Add-Finding 'HIGH' '疑似云服务密钥' $relative $lineNumber $line.Trim()
      continue
    }

    if ($line -match '(?i)[''"]?\b(api[_-]?key|secret[_-]?key|access[_-]?key|auth[_-]?token|bearer)\b[''"]?\s*[:=]\s*[''"]([^''"]{16,})[''"]') {
      $value = $Matches[2]
      if ($value -notmatch '(?i)^(your|example|placeholder|xxx|test|demo)') {
        Add-Finding 'HIGH' '疑似 API Key / Token' $relative $lineNumber $line.Trim()
        continue
      }
    }

    if ($line -match '(?i)[''"]?\b(storePassword|keyPassword|password|passwd|pwd)\b[''"]?\s*[:=]\s*(.+)$') {
      $fieldName = $Matches[1]
      $value = $Matches[2].Trim().TrimEnd(',').Trim()
      if ($value -match $encryptedBlob) {
        Add-Finding 'WARN' 'DevEco 加密口令（未明文）' $relative $lineNumber "$fieldName = 0000…（加密）"
      } elseif ($value -match '(?i)^[''"]?(\$|\{\{|YOUR_|PLACEHOLDER|CHANGE_ME|<)') {
        Add-Finding 'INFO' '口令占位符' $relative $lineNumber $line.Trim()
      } else {
        Add-Finding 'HIGH' '明文口令' $relative $lineNumber $line.Trim()
      }
      continue
    }

    if ($line -match 'C:\\+Users\\+[^\\''" ]+') {
      Add-Finding 'WARN' '机器绝对路径' $relative $lineNumber $line.Trim()
      continue
    }

    if ($line -match '(?i)\.(p12|p7b|cer|pem|jks)\b') {
      Add-Finding 'INFO' '签名文件引用' $relative $lineNumber $line.Trim()
    }
  }
}

Write-Host ''
Write-Host '================ 凭据与敏感信息扫描（P0-02）================' -ForegroundColor Cyan
Write-Host ("扫描文件数：{0}（{1}）" -f $files.Count, $(if ($All) { '含构建产物' } else { '已排除构建产物' }))

$high = @($findings | Where-Object Level -eq 'HIGH')
$warn = @($findings | Where-Object Level -eq 'WARN')
$info = @($findings | Where-Object Level -eq 'INFO')

$shown = $high + $warn
if ($All) { $shown = $shown + $info }

foreach ($item in $shown) {
  $color = 'Gray'
  if ($item.Level -eq 'HIGH') { $color = 'Red' }
  elseif ($item.Level -eq 'WARN') { $color = 'Yellow' }
  Write-Host ("[{0}] {1}  {2}:{3}" -f $item.Level, $item.Kind, $item.File, $item.Line) -ForegroundColor $color
  Write-Host ("       {0}" -f $item.Snippet) -ForegroundColor DarkGray
}

Write-Host '------------------------------------------------------------'
Write-Host ("HIGH {0} 项 / WARN {1} 项 / INFO {2} 项" -f $high.Count, $warn.Count, $info.Count)

if ($high.Count -gt 0) {
  Write-Host '结论：发现明文凭据，禁止交付；请清除并轮换密钥。' -ForegroundColor Red
  exit 1
}

if ($FailOnWarn -and $warn.Count -gt 0) {
  Write-Host '结论：严格模式下 WARN 视为不通过（用于交付包复检）。' -ForegroundColor Red
  exit 1
}

Write-Host '结论：未发现明文凭据。WARN 项（DevEco 加密口令/机器路径）只允许留在本机，不得进入交付包。' -ForegroundColor Green
exit 0
