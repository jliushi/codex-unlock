@echo off
rem 手动立即执行一次补丁（计划任务每 2 分钟也会跑）
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0patch-cua.ps1" %*
if errorlevel 1 powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0patch-cua.ps1" %*
pause
