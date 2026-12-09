#requires -version 5.1
<#
  install.ps1 — 打补丁 + 注册守护计划任务

  用法:
    powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 -Uninstall
#>
[CmdletBinding()]
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$TaskName = 'CodexCuaUnlock'
$Patcher  = Join-Path $Root 'patch-cua.ps1'

if ($Uninstall) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host "已注销计划任务 $TaskName"
    } else {
        Write-Host "计划任务 $TaskName 不存在"
    }
    Write-Host "文件未还原；需要还原请运行 restore.ps1"
    return
}

if (-not (Test-Path $Patcher)) { throw "找不到 $Patcher" }

# 优先用 pwsh（PS7 默认按 UTF-8 读脚本，不会因为 BOM 丢失而解析失败）
$ShellExe = 'powershell.exe'
$pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
if ($pwsh) { $ShellExe = $pwsh.Source }
Write-Host "使用 shell: $ShellExe"

# 1) 立即打一次
Write-Host '--- 打补丁 ---'
& $ShellExe -NoProfile -ExecutionPolicy Bypass -File $Patcher

# 2) 注册守护任务：登录时 + 每 2 分钟
$action = New-ScheduledTaskAction -Execute $ShellExe `
    -Argument ('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Quiet' -f $Patcher)

$triggers = @(
    (New-ScheduledTaskTrigger -AtLogOn -User ("{0}\{1}" -f $env:USERDOMAIN, $env:USERNAME))
    (New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(1)) `
        -RepetitionInterval (New-TimeSpan -Minutes 2) `
        -RepetitionDuration (New-TimeSpan -Days 3650))
)

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $triggers `
    -Settings $settings -Description 'Codex Computer Use / Browser 文档减负守护' -Force | Out-Null

Write-Host ''
Write-Host "已注册计划任务: $TaskName (登录时 + 每 2 分钟)"
Write-Host "日志: $(Join-Path $Root 'guard.log')"
Write-Host "备份: $(Join-Path $Root 'backup\original')"
