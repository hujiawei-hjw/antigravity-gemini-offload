<#
.SYNOPSIS
    一键卸载 antigravity-gemini-offload 的全局规则与技能。
.DESCRIPTION
    仅移除 rules/gemini-desktop-offload.md 与 skills/gemini-desktop-offload/，
    不会修改用户的其他规则、技能或 skills.json。传入 -RemoveState 可同时清理本地状态目录。
#>
[CmdletBinding()]
param(
    [string]$TargetConfigRoot = (Join-Path $env:USERPROFILE '.gemini\config'),
    [switch]$RemoveState,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$dstRule = Join-Path $TargetConfigRoot 'rules\gemini-desktop-offload.md'
$dstSkillDir = Join-Path $TargetConfigRoot 'skills\gemini-desktop-offload'
$stateDir = Join-Path $env:LOCALAPPDATA 'gemini-task-runner'

Write-Output '=== antigravity-gemini-offload 一键卸载 ==='

if ($DryRun) {
    Write-Output "[DryRun] 拟删除规则: $dstRule"
    Write-Output "[DryRun] 拟删除技能: $dstSkillDir"
    if ($RemoveState) { Write-Output "[DryRun] 拟删除状态目录: $stateDir" }
    exit 0
}

if (Test-Path -LiteralPath $dstRule) {
    Remove-Item -LiteralPath $dstRule -Force
    Write-Output "已移除规则: $dstRule"
} else {
    Write-Output "规则不存在（跳过）: $dstRule"
}

if (Test-Path -LiteralPath $dstSkillDir) {
    Remove-Item -LiteralPath $dstSkillDir -Recurse -Force
    Write-Output "已移除技能目录: $dstSkillDir"
} else {
    Write-Output "技能目录不存在（跳过）: $dstSkillDir"
}

if ($RemoveState) {
    if (Test-Path -LiteralPath $stateDir) {
        Remove-Item -LiteralPath $stateDir -Recurse -Force
        Write-Output "已清理状态目录: $stateDir"
    } else {
        Write-Output "状态目录不存在（跳过）: $stateDir"
    }
}

Write-Output '卸载完成。'
