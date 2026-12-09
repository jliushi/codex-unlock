#requires -version 5.1
<#
  restore.ps1 — 从 backup\original 还原被替换的插件文档

  用法:
    powershell -NoProfile -ExecutionPolicy Bypass -File restore.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File restore.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param()

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$BackupRoot = Join-Path $Root 'backup\original'

if (-not (Test-Path $BackupRoot)) { throw "没有备份目录: $BackupRoot" }

# homeTag -> 原始 home 路径
$homes = @()
if ($env:CODEX_HOME) { $homes += $env:CODEX_HOME }
$homes += (Join-Path $env:USERPROFILE '.codex')
$homes = @($homes | Select-Object -Unique)

$utf8 = New-Object System.Text.UTF8Encoding($false)
function Get-Tag([string]$p) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $h = ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($p.ToLowerInvariant()))) -replace '-', '').ToLowerInvariant()
        $h.Substring(0, 8)
    } finally { $sha.Dispose() }
}

$n = 0
$sp = $PSCmdlet
foreach ($h in $homes) {
    if (-not (Test-Path $h)) { continue }
    $tagDir = Join-Path $BackupRoot (Get-Tag (Resolve-Path $h).Path)
    if (-not (Test-Path $tagDir)) { continue }
    Get-ChildItem -LiteralPath $tagDir -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($tagDir.Length).TrimStart('\')
        $dest = Join-Path $h $rel
        if ($sp.ShouldProcess($dest, 'restore')) {
            $dir = Split-Path -Parent $dest
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
            Write-Host "restored $dest"
            $n++
        }
    }
}
Write-Host "共还原 $n 个文件。建议随后 uninstall 计划任务，否则 2 分钟后会被重新打补丁。"
