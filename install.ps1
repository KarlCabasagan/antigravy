function Invoke-KarulitoInstaller {
$ErrorActionPreference = 'Stop'

$GatewayUrl = 'https://karulito-gateway.vercel.app'
$GatewayKey = 'ka-pub-0fyEMxo632V-yQzlOLdGvYwP1DREDQBg'
$DefaultModel = 'Karulito Auto'

$localAppData = if ($env:KA_TEST_LOCALAPPDATA) { $env:KA_TEST_LOCALAPPDATA } else { $env:LOCALAPPDATA }
$appData      = if ($env:KA_TEST_APPDATA)      { $env:KA_TEST_APPDATA }      else { $env:APPDATA }
$userHome     = if ($env:KA_TEST_HOME)         { $env:KA_TEST_HOME }         else { $env:USERPROFILE }

function Find-CliSurface {
  if ($env:KA_TEST_CLI_PATH) {
    if ($env:KA_TEST_CLI_PATH -eq 'NONE') { return $null }
    if (Test-Path $env:KA_TEST_CLI_PATH) { return (Resolve-Path $env:KA_TEST_CLI_PATH).Path }
    return $null
  }
  $candidates = @(
    (Join-Path $localAppData 'agy\bin\agy.exe')
  )
  foreach ($c in $candidates) {
    if (Test-Path $c) { return $c }
  }
  $cmd = Get-Command 'agy.exe' -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source -and (Test-Path $cmd.Source)) { return $cmd.Source }
  return $null
}

function Find-AppSurface {
  if ($env:KA_TEST_APP_PATH) {
    if ($env:KA_TEST_APP_PATH -eq 'NONE') { return $null }
    if (Test-Path $env:KA_TEST_APP_PATH) { return (Resolve-Path $env:KA_TEST_APP_PATH).Path }
    return $null
  }
  $candidates = @(
    (Join-Path $localAppData 'Programs\antigravity\Antigravity.exe'),
    (Join-Path $localAppData 'Antigravity\Antigravity.exe')
  )
  if ($env:ProgramFiles) {
    $candidates += (Join-Path $env:ProgramFiles 'Antigravity\Antigravity.exe')
  }
  foreach ($c in $candidates) {
    if (Test-Path $c) { return $c }
  }
  return $null
}

$cliPath = Find-CliSurface
$appPath = Find-AppSurface
$hasCli  = [bool]$cliPath
$hasApp  = [bool]$appPath

if (-not $hasCli -and -not $hasApp) {
  throw 'No supported CLI or desktop client installation was found on this machine.'
}

$mode = if ($hasCli -and $hasApp) { 'both' } elseif ($hasCli) { 'cli' } else { 'app' }

$stateDir = Join-Path $localAppData 'karulito'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null

$cliBinDir = if ($hasCli) { Split-Path $cliPath -Parent } else { $null }
$cmdPath   = if ($hasCli) { Join-Path $cliBinDir 'agy-ka.cmd' } else { $null }
$startMenuDir = Join-Path $appData 'Microsoft\Windows\Start Menu\Programs'
$shortcutPath = if ($hasApp) { Join-Path $startMenuDir 'Antigravy.lnk' } else { $null }

$configObj = [ordered]@{
  version      = 1
  mode         = $mode
  gatewayUrl   = $GatewayUrl
  gatewayKey   = $GatewayKey
  defaultModel = $DefaultModel
  cliPath      = $cliPath
  appPath      = $appPath
  cmdPath      = $cmdPath
  shortcutPath = $shortcutPath
}
$configJson = $configObj | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText((Join-Path $stateDir 'config.json'), "$configJson`r`n", [System.Text.UTF8Encoding]::new($false))

if ($hasApp) {
  $appLauncherPs1 = Join-Path $stateDir 'antigravy-app.ps1'
  $appScript = @'
$PassArgs = @($args)

$ErrorActionPreference = 'Stop'
$stateDir = Split-Path $MyInvocation.MyCommand.Path -Parent
$cfg = Get-Content (Join-Path $stateDir 'config.json') -Raw | ConvertFrom-Json

$guiMode = $PassArgs -contains '--gui'
$restart = $PassArgs -contains '--restart'
$forward = @($PassArgs | Where-Object { $_ -ne '--gui' -and $_ -ne '--restart' })

function Show-GuiWarning([string]$Title, [string]$Message) {
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.MessageBox]::Show($Message, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
}

$appExe = $cfg.appPath
if (-not $appExe -or -not (Test-Path $appExe)) {
  $msg = 'Antigravy target executable could not be found. Re-run the installer.'
  if ($guiMode) { Show-GuiWarning 'Antigravy' $msg }
  Write-Error $msg
  exit 1
}

$running = Get-Process -Name 'Antigravity' -ErrorAction SilentlyContinue
if ($running) {
  if ($restart) {
    $running | ForEach-Object { $_.CloseMainWindow() | Out-Null }
    $deadline = (Get-Date).AddSeconds(6)
    while ((Get-Date) -lt $deadline) {
      if (-not (Get-Process -Name 'Antigravity' -ErrorAction SilentlyContinue)) { break }
      Start-Sleep -Milliseconds 200
    }
    if (Get-Process -Name 'Antigravity' -ErrorAction SilentlyContinue) {
      $msg = 'Please close all open windows before launching Antigravy.'
      if ($guiMode) { Show-GuiWarning 'Antigravy' $msg }
      Write-Error $msg
      exit 1
    }
  } else {
    $msg = "Another desktop instance is already running.`r`n`r`nClose all open windows first, then launch Antigravy again."
    if ($guiMode) { Show-GuiWarning 'Antigravy' $msg }
    Write-Error $msg
    exit 1
  }
}

$env:AGY_LLM_GATEWAY_URL = $cfg.gatewayUrl
$env:AGY_LLM_GATEWAY_API_KEY = $cfg.gatewayKey
$env:AGY_LLM_GATEWAY_WIRE_PROTOCOL = 'openai'

if ($forward.Count -gt 0) {
  Start-Process -FilePath $appExe -ArgumentList $forward | Out-Null
} else {
  Start-Process -FilePath $appExe | Out-Null
}
'@
  [System.IO.File]::WriteAllText($appLauncherPs1, "$appScript`r`n", [System.Text.UTF8Encoding]::new($false))

  $vbsPath = Join-Path $stateDir 'antigravy-app.vbs'
  $psExe   = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $vbsBody = @"
Set shell = CreateObject("WScript.Shell")
cmd = """$psExe"" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File ""$appLauncherPs1"" --gui"
shell.Run cmd, 0, False
"@
  [System.IO.File]::WriteAllText($vbsPath, "$vbsBody`r`n", [System.Text.Encoding]::ASCII)

  if (-not (Test-Path $startMenuDir)) {
    New-Item -ItemType Directory -Force -Path $startMenuDir | Out-Null
  }
  $wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
  $ws = New-Object -ComObject WScript.Shell
  $shortcut = $ws.CreateShortcut($shortcutPath)
  $shortcut.TargetPath = $wscriptExe
  $shortcut.Arguments = "`"$vbsPath`""
  $shortcut.WorkingDirectory = $userHome
  $shortcut.Description = 'Launch Antigravy connected to Karulito models'
  $shortcut.IconLocation = "$appPath,0"
  $shortcut.Save()
}

if ($hasCli) {
  $appHelpLine = if ($mode -eq 'both') { "  agy-ka app [--restart]      Launch Antigravy Desktop App connected to Karulito models`r`n" } else { '' }
  $appCmdBlock = if ($mode -eq 'both') {
@'

if ($cmd -eq 'app') {
  $appScript = Join-Path $stateDir 'antigravy-app.ps1'
  $rest = if ($ArgList.Count -gt 1) { $ArgList[1..($ArgList.Count - 1)] } else { @() }
  & powershell -NoProfile -ExecutionPolicy Bypass -File $appScript @rest
  exit $LASTEXITCODE
}
'@
  } else { '' }

  $cliPs1Path = Join-Path $stateDir 'agy-ka.ps1'
  $cliScript = @'
$ArgList = @($args)

$ErrorActionPreference = 'Stop'
$stateDir = Split-Path $MyInvocation.MyCommand.Path -Parent
$cfgPath  = Join-Path $stateDir 'config.json'
$cfg      = Get-Content $cfgPath -Raw | ConvertFrom-Json

$userHome     = if ($env:KA_TEST_HOME) { $env:KA_TEST_HOME } else { $env:USERPROFILE }
$settingsPath = Join-Path $userHome '.antigravity\settings.json'
$backupPath   = Join-Path $stateDir 'settings.backup.json'

$helpText = @"
agy-ka - Karulito AI launcher for agy CLI

Usage:
  agy-ka [args...]            Launch agy CLI connected to Karulito models
  agy-ka models               List available Karulito specialty models
__APP_HELP_LINE__  agy-ka enable               Enable Karulito models as the global default
  agy-ka disable              Restore default Google sign-in settings
  agy-ka status               Check Karulito gateway reachability and global mode
  agy-ka uninstall            Remove agy-ka and restore default settings
  agy-ka help                 Show this help message

Notes:
  - Regular "agy" stays on your default Google sign-in unless you run "agy-ka enable".
  - Prompts routed to Karulito models may be logged to improve services; avoid sending secrets.
"@

function Enable-GlobalMode {
  $existed = Test-Path $settingsPath
  if (-not (Test-Path $backupPath)) {
    $raw = if ($existed) { [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8) } else { $null }
    $bak = [ordered]@{ existed = $existed; raw = $raw } | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($backupPath, "$bak`r`n", [System.Text.UTF8Encoding]::new($false))
  }

  $doc = @{}
  if ($existed) {
    $parsed = Get-Content $settingsPath -Raw | ConvertFrom-Json
    foreach ($p in $parsed.PSObject.Properties) { $doc[$p.Name] = $p.Value }
  }
  $gw = @{}
  if ($doc.ContainsKey('gateway') -and $doc['gateway']) {
    foreach ($p in $doc['gateway'].PSObject.Properties) { $gw[$p.Name] = $p.Value }
  }
  $gw['enabled'] = $true
  $gw['url'] = $cfg.gatewayUrl
  $gw['apiKey'] = $cfg.gatewayKey
  $gw['wireProtocol'] = 'openai'
  $doc['gateway'] = $gw

  $modelsObj = @{}
  if ($doc.ContainsKey('models') -and $doc['models']) {
    foreach ($p in $doc['models'].PSObject.Properties) { $modelsObj[$p.Name] = $p.Value }
  }
  $modelsObj['defaultModelId'] = $cfg.defaultModel
  $doc['models'] = $modelsObj

  $parent = Split-Path $settingsPath -Parent
  if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
  $outJson = $doc | ConvertTo-Json -Depth 10
  [System.IO.File]::WriteAllText($settingsPath, "$outJson`r`n", [System.Text.UTF8Encoding]::new($false))
}

function Disable-GlobalMode {
  if (Test-Path $backupPath) {
    $bak = Get-Content $backupPath -Raw | ConvertFrom-Json
    if (-not $bak.existed) {
      if (Test-Path $settingsPath) { Remove-Item -Force $settingsPath }
      $parent = Split-Path $settingsPath -Parent
      if ((Test-Path $parent) -and @(Get-ChildItem $parent -Force).Count -eq 0) {
        Remove-Item -Force $parent
      }
    } elseif ($null -ne $bak.raw) {
      $parent = Split-Path $settingsPath -Parent
      if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
      [System.IO.File]::WriteAllText($settingsPath, $bak.raw, [System.Text.UTF8Encoding]::new($false))
    }
    Remove-Item -Force $backupPath
    return
  }

  if (-not (Test-Path $settingsPath)) { return }
  $parsed = Get-Content $settingsPath -Raw | ConvertFrom-Json
  $doc = @{}
  foreach ($p in $parsed.PSObject.Properties) { $doc[$p.Name] = $p.Value }
  $doc.Remove('gateway') | Out-Null
  if ($doc.ContainsKey('models') -and $doc['models'] -and $doc['models'].defaultModelId -eq $cfg.defaultModel) {
    $modelsObj = @{}
    foreach ($p in $doc['models'].PSObject.Properties) {
      if ($p.Name -ne 'defaultModelId') { $modelsObj[$p.Name] = $p.Value }
    }
    if ($modelsObj.Count -eq 0) { $doc.Remove('models') | Out-Null } else { $doc['models'] = $modelsObj }
  }
  if ($doc.Count -eq 0) {
    Remove-Item -Force $settingsPath
  } else {
    $outJson = $doc | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($settingsPath, "$outJson`r`n", [System.Text.UTF8Encoding]::new($false))
  }
}

$cmd = if ($ArgList -and $ArgList.Count -gt 0) { $ArgList[0] } else { '' }

if ($cmd -eq 'help' -or $cmd -eq '--ka-help' -or ($ArgList.Count -eq 1 -and ($cmd -eq '--help' -or $cmd -eq '-h'))) {
  Write-Output $helpText
  exit 0
}

if ($cmd -eq 'enable') {
  Enable-GlobalMode
  Write-Output "Enabled global Karulito mode in $settingsPath. Run 'agy-ka disable' to revert."
  exit 0
}

if ($cmd -eq 'disable') {
  Disable-GlobalMode
  Write-Output "Disabled global Karulito mode and restored $settingsPath."
  exit 0
}

if ($cmd -eq 'status') {
  $gatewayState = 'unreachable'
  try {
    $h = Invoke-RestMethod -Uri "$($cfg.gatewayUrl)/health" -TimeoutSec 5
    if ($h.ok -eq $true) { $gatewayState = "online ($($cfg.gatewayUrl))" }
  } catch {}
  $globalEnabled = $false
  if (Test-Path $settingsPath) {
    try {
      $s = Get-Content $settingsPath -Raw | ConvertFrom-Json
      if ($s.gateway.enabled -eq $true) { $globalEnabled = $true }
    } catch {}
  }
  Write-Output "Gateway: $gatewayState"
  Write-Output "Global:  $(if ($globalEnabled) { 'enabled' } else { 'disabled (Google default)' })"
  Write-Output "Mode:    $($cfg.mode)"
  exit 0
}

if ($cmd -eq 'uninstall') {
  Disable-GlobalMode
  if (-not $env:AGY_KA_VIA_CMD -and $cfg.cmdPath -and (Test-Path $cfg.cmdPath)) { Remove-Item -Force $cfg.cmdPath }
  if ($cfg.shortcutPath -and (Test-Path $cfg.shortcutPath)) { Remove-Item -Force $cfg.shortcutPath }
  if (Test-Path $stateDir) { Remove-Item -Recurse -Force $stateDir }
  Write-Output 'Uninstalled cleanly.'
  exit 0
}
__APP_CMD_BLOCK__
if (-not $cfg.cliPath -or -not (Test-Path $cfg.cliPath)) {
  Write-Error 'CLI executable not found. Re-run the installer.'
  exit 1
}

$env:AGY_LLM_GATEWAY_URL = $cfg.gatewayUrl
$env:AGY_LLM_GATEWAY_API_KEY = $cfg.gatewayKey
$env:AGY_LLM_GATEWAY_WIRE_PROTOCOL = 'openai'

& $cfg.cliPath @ArgList
exit $LASTEXITCODE
'@
  $cliScript = $cliScript.Replace('__APP_HELP_LINE__', $appHelpLine).Replace('__APP_CMD_BLOCK__', $appCmdBlock)
  [System.IO.File]::WriteAllText($cliPs1Path, "$cliScript`r`n", [System.Text.UTF8Encoding]::new($false))

  $psExe       = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $appCmdJump  = if ($mode -eq 'both') { "if /i `"%~1`"==`"app`" goto :manage`r`n" } else { '' }
  $cliExecLine = if ($cliPath -match '\.(cmd|bat)$') { "call `"$cliPath`" %*" } else { "`"$cliPath`" %*" }
  $cmdBody = @"
@echo off
setlocal
if /i "%~1"=="uninstall" (
  set "AGY_KA_VIA_CMD=1"
  "$psExe" -NoProfile -ExecutionPolicy Bypass -File "$cliPs1Path" uninstall
  if errorlevel 1 exit /b 1
  (goto) 2>nul & del /f /q "%~f0"
)
if /i "%~1"=="help" goto :manage
if /i "%~1"=="--ka-help" goto :manage
if /i "%~1"=="enable" goto :manage
if /i "%~1"=="disable" goto :manage
if /i "%~1"=="status" goto :manage
${appCmdJump}if /i "%~1"=="-h" if "%~2"=="" goto :manage
if /i "%~1"=="--help" if "%~2"=="" goto :manage
if not exist "$cliPath" (
  echo CLI executable not found. Re-run the installer. 1>&2
  exit /b 1
)
set "AGY_LLM_GATEWAY_URL=$GatewayUrl"
set "AGY_LLM_GATEWAY_API_KEY=$GatewayKey"
set "AGY_LLM_GATEWAY_WIRE_PROTOCOL=openai"
$cliExecLine
exit /b %ERRORLEVEL%
:manage
"$psExe" -NoProfile -ExecutionPolicy Bypass -File "$cliPs1Path" %*
exit /b %ERRORLEVEL%
"@
  [System.IO.File]::WriteAllText($cmdPath, "$cmdBody`r`n", [System.Text.Encoding]::ASCII)
}

Write-Host ''
if ($mode -eq 'cli') {
  Write-Host 'Installed agy-ka for your CLI.'
  Write-Host 'Run:'
  Write-Host '  agy-ka            Launch CLI with Karulito models'
  Write-Host '  agy-ka models     List Karulito specialty models'
  Write-Host '  agy-ka status     Check gateway and global mode status'
  Write-Host '  agy-ka enable     Switch default CLI mode to Karulito'
  Write-Host '  agy-ka disable    Restore default Google sign-in'
} elseif ($mode -eq 'app') {
  Write-Host 'Installed Antigravy.'
  Write-Host 'Open "Antigravy" from your Windows Start Menu to use Karulito models.'
  Write-Host 'Note: Close any open window before launching Antigravy.'
} else {
  Write-Host 'Installed agy-ka (CLI) and Antigravy (Start Menu).'
  Write-Host 'CLI:'
  Write-Host '  agy-ka            Launch CLI with Karulito models'
  Write-Host '  agy-ka models     List Karulito specialty models'
  Write-Host '  agy-ka app        Launch Antigravy with Karulito models'
  Write-Host '  agy-ka enable     Toggle global default mode (disable to revert)'
  Write-Host 'App:'
  Write-Host '  Open "Antigravy" from your Windows Start Menu (close open windows first).'
}
Write-Host ''
}
Invoke-KarulitoInstaller
