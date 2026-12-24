# 知跃 AI - 答辩上场前环境自检
#
# 用法（工程根目录）：
#   powershell -ExecutionPolicy Bypass -File tools\defense-preflight.ps1
#   powershell -ExecutionPolicy Bypass -File tools\defense-preflight.ps1 -Model 'qwen2.5:1.5b'
#   powershell -ExecutionPolicy Bypass -File tools\defense-preflight.ps1 -SkipOllama
#
# 作用：把「设备连上 / 应用已装 / 本机模型可预热并建立 rport / 应用可启动」四步
#       一次性检查完，任一项失败会给出可执行的修复命令。
# 说明：本脚本只做检查、模型预热与端口转发，不修改代码、不写学习数据。

param(
  [string]$Device = '127.0.0.1:5555',
  [string]$BundleName = 'com.zhiyue.app',
  [string]$Hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
  [int]$OllamaPort = 11434,
  [string]$Model = 'qwen2.5:1.5b',
  [switch]$SkipOllama
)

$ErrorActionPreference = 'Continue'
$failed = @()
$warned = @()

function Write-Step([string]$Text) {
  Write-Host ""
  Write-Host "=== $Text ===" -ForegroundColor Cyan
}

function Report([string]$Name, [bool]$Ok, [string]$Fix, [bool]$Critical = $true) {
  if ($Ok) {
    Write-Host ("[PASS] {0}" -f $Name) -ForegroundColor Green
  } else {
    Write-Host ("[FAIL] {0}" -f $Name) -ForegroundColor Red
    if ($Fix) { Write-Host ("       修复：{0}" -f $Fix) -ForegroundColor Yellow }
    if ($Critical) { $script:failed += $Name } else { $script:warned += $Name }
  }
}

Write-Step '1/4 设备连接'
if (-not (Test-Path $Hdc)) {
  Report '找到 hdc 可执行文件' $false '在 -Hdc 参数里指定自己的 hdc 路径' $true
} else {
  $targets = (& $Hdc list targets) -join ' '
  if ($targets -notmatch [regex]::Escape($Device)) {
    & $Hdc tconn $Device | Out-Null
    Start-Sleep -Seconds 2
    $targets = (& $Hdc list targets) -join ' '
  }
  Report "设备在线（$Device）" ($targets -match [regex]::Escape($Device)) `
    '先启动模拟器：& ''D:\Dev code\DevEco Studio\tools\emulator\Emulator.exe'' -start ''Mate 90 Pro'''
}

Write-Step '2/4 应用安装状态'
if ($failed.Count -gt 0) {
  Write-Host '设备未就绪，跳过安装检查' -ForegroundColor Yellow
} else {
  $bundles = (& $Hdc -t $Device shell 'bm dump -a') -join ' '
  Report "已安装 $BundleName" ($bundles -match [regex]::Escape($BundleName)) `
    'hdc -t 127.0.0.1:5555 install -r release\zhiyueAI2_pro-defense.hap'
}

Write-Step '3/4 本机模型端口转发（Ollama）'
if ($SkipOllama) {
  Write-Host '已按参数跳过（-SkipOllama）' -ForegroundColor Yellow
} else {
  $serverOk = $false
  $modelFound = $false
  $warmOk = $false
  try {
    $tags = (& curl.exe -s -m 4 ("http://127.0.0.1:{0}/api/tags" -f $OllamaPort)) -join "`n"
    $tagsJson = $tags | ConvertFrom-Json
    $serverOk = ($null -ne $tagsJson.models)
    if ($serverOk) {
      foreach ($item in $tagsJson.models) {
        if ($item.name -eq $Model) { $modelFound = $true; break }
      }
    }
  } catch {
    $serverOk = $false
  }
  if ($modelFound) {
    try {
      $body = @{
        model = $Model
        prompt = 'Reply with OK only.'
        stream = $false
        options = @{ num_predict = 1 }
      } | ConvertTo-Json -Depth 6 -Compress
      $bodyFile = Join-Path $env:TEMP 'zhiyue-preflight-warm.json'
      [System.IO.File]::WriteAllText($bodyFile, $body, (New-Object System.Text.UTF8Encoding($false)))
      $warm = (& curl.exe -s -m 90 -H 'Content-Type: application/json' --data-binary "@$bodyFile" ("http://127.0.0.1:{0}/api/generate" -f $OllamaPort)) -join "`n"
      $warmExit = $LASTEXITCODE
      Remove-Item -LiteralPath $bodyFile -Force -ErrorAction SilentlyContinue
      $warmJson = $warm | ConvertFrom-Json
      $warmOk = ($warmExit -eq 0 -and $null -ne $warmJson.response)
    } catch {
      $warmOk = $false
    }
  }
  Report "本机 Ollama 模型已预热（$Model / 127.0.0.1:$OllamaPort）" ($serverOk -and $modelFound -and $warmOk) `
    "先启动 Ollama；如未安装模型执行 ollama pull $Model；或改用 -SkipOllama + DeepSeek Key"
  if (($serverOk -and $modelFound -and $warmOk) -and $failed.Count -eq 0) {
    & $Hdc -t $Device rport ("tcp:{0} tcp:{0}" -f $OllamaPort) | Out-Null
    Start-Sleep -Milliseconds 500
    $ports = (& $Hdc -t $Device fport ls) -join ' '
    Report '设备端口转发已建立（rport）' ($ports -match [regex]::Escape("tcp:$OllamaPort")) `
      '重新执行：hdc -t 127.0.0.1:5555 rport tcp:11434 tcp:11434'
  }
}

Write-Step '4/4 启动应用'
if ($failed.Count -eq 0) {
  & $Hdc -t $Device shell 'aa start -a EntryAbility -b com.zhiyue.app' | Out-Null
  Start-Sleep -Seconds 2
  $ps = (& $Hdc -t $Device shell ("pidof {0}" -f $BundleName)) -join ' '
  Report '应用进程已启动' ($ps -match '\d+') '在设备上手动点开「知跃」图标'
} else {
  Write-Host '前置检查失败，跳过启动' -ForegroundColor Yellow
}

Write-Host ''
if ($failed.Count -eq 0) {
  Write-Host '结论：环境就绪。接着在 App 内执行「导师 → 配置 → 测试连接」确认返回 OK。' -ForegroundColor Green
  if ($warned.Count -gt 0) { Write-Host ("提醒项：{0}" -f ($warned -join '；')) -ForegroundColor Yellow }
  exit 0
} else {
  Write-Host ("结论：{0} 项未就绪，按上面的修复命令处理后重跑本脚本。" -f $failed.Count) -ForegroundColor Red
  exit 1
}
