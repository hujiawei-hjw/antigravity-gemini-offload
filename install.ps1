<#
.SYNOPSIS
    一键安装 antigravity-gemini-offload 到 Antigravity 全局配置目录（~/.gemini/config）。
.DESCRIPTION
    将全局路由规则 rules/gemini-desktop-offload.md 与全局技能 skills/gemini-desktop-offload/
    安装到目标配置目录，不修改用户已有的其他规则、技能或 skills.json。
#>
[CmdletBinding()]
param(
    [string]$TargetConfigRoot = (Join-Path $env:USERPROFILE '.gemini\config'),
    [switch]$SkipEnvCheck,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$srcRule = Join-Path $repoRoot 'rules\gemini-desktop-offload.md'
$srcSkillDir = Join-Path $repoRoot 'skills\gemini-desktop-offload'

if (-not (Test-Path -LiteralPath $srcRule -PathType Leaf)) {
    throw "未找到规则源文件：$srcRule"
}
if (-not (Test-Path -LiteralPath $srcSkillDir -PathType Container)) {
    throw "未找到技能源目录：$srcSkillDir"
}

Write-Output '=== antigravity-gemini-offload 一键安装 ==='

# 1. 环境基础检查（Windows 版本与 Gemini 客户端）
if (-not $SkipEnvCheck) {
    $os = Get-CimInstance Win32_OperatingSystem
    $ver = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
    Write-Output ("系统版本: {0} {1} (Build {2}, ProductType {3})" -f $os.Caption, $ver, $os.BuildNumber, $os.ProductType)
    if ($os.ProductType -ne 1 -or [int]$os.BuildNumber -lt 26100) {
        Write-Warning '当前系统不满足 Windows 11 24H2 (Build 26100+) 要求，官方 Gemini 客户端可能无法使用本机文件夹任务模式。'
    }

    $geminiRoot = Join-Path $env:LOCALAPPDATA 'Google\Gemini'
    $geminiExes = @(Get-ChildItem -LiteralPath $geminiRoot -Filter 'Gemini.exe' -Recurse -ErrorAction SilentlyContinue)
    if ($geminiExes.Count -eq 0) {
        Write-Warning "未在 $geminiRoot 检测到官方 Gemini Windows 客户端。请先前往 https://gemini.google/desktop/ 安装。"
    } else {
        $latest = $geminiExes | Sort-Object { $_.VersionInfo.ProductVersion } -Descending | Select-Object -First 1
        Write-Output ("Gemini 客户端: {0} (v{1})" -f $latest.FullName, $latest.VersionInfo.ProductVersion)
    }
}

$dstRulesDir = Join-Path $TargetConfigRoot 'rules'
$dstRule = Join-Path $dstRulesDir 'gemini-desktop-offload.md'
$dstSkillsDir = Join-Path $TargetConfigRoot 'skills'
$dstSkillDir = Join-Path $dstSkillsDir 'gemini-desktop-offload'
$dstScript = Join-Path $dstSkillDir 'scripts\Invoke-GeminiTask.ps1'

Write-Output "目标配置根目录: $TargetConfigRoot"
Write-Output "  规则目标: $dstRule"
Write-Output "  技能目标: $dstSkillDir"

if ($DryRun) {
    Write-Output '[DryRun] 预览模式，未写入任何文件。'
    exit 0
}

# 2. 复制规则与技能文件（不触碰用户其他配置与 skills.json）
New-Item -ItemType Directory -Path $dstRulesDir -Force | Out-Null
New-Item -ItemType Directory -Path $dstSkillsDir -Force | Out-Null

Copy-Item -LiteralPath $srcRule -Destination $dstRule -Force
if (Test-Path -LiteralPath $dstSkillDir) {
    Remove-Item -LiteralPath $dstSkillDir -Recurse -Force
}
Copy-Item -LiteralPath $srcSkillDir -Destination $dstSkillDir -Recurse -Force

# 3. 校验安装后的规则具备 trigger: always_on 且主脚本带 UTF-8 BOM
$ruleText = [System.IO.File]::ReadAllText($dstRule, [System.Text.Encoding]::UTF8)
if ($ruleText -notmatch '(?m)^trigger:\s*always_on\s*$') {
    throw "安装校验失败：全局规则缺少 trigger: always_on 头部，Antigravity 将不会自动加载该规则：$dstRule"
}
if (-not (Test-Path -LiteralPath $dstScript -PathType Leaf)) {
    throw "安装校验失败，未找到主脚本：$dstScript"
}
$bytes = [System.IO.File]::ReadAllBytes($dstScript)
if ($bytes.Length -lt 3 -or $bytes[0] -ne 239 -or $bytes[1] -ne 187 -or $bytes[2] -ne 191) {
    $raw = [System.IO.File]::ReadAllText($dstScript, [System.Text.Encoding]::UTF8)
    [System.IO.File]::WriteAllText($dstScript, $raw, (New-Object System.Text.UTF8Encoding($true)))
}

# 4. 若 Gemini 正在运行且未跳过体检，顺带跑一次只读 check
if (-not $SkipEnvCheck) {
    $running = @(Get-Process Gemini -ErrorAction SilentlyContinue | Where-Object {
        $_.MainWindowHandle -ne 0 -and $_.Path -like "$env:LOCALAPPDATA\Google\Gemini\*"
    })
    if ($running.Count -eq 1) {
        Write-Output '--- 正在执行只读窗口体检 ---'
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & powershell.exe -NoProfile -File $dstScript -Action check
        $ErrorActionPreference = $prevEap
    } else {
        Write-Output '提示：当前未检测到唯一运行中的 Gemini 主窗口，安装完成后打开并登录中文版 Gemini 桌面客户端即可使用。'
    }
}

Write-Output ''
Write-Output '安装完成！在 Antigravity 中开启新对话即可自动生效。'
Write-Output '如需卸载，请运行：powershell.exe -NoProfile -File .\uninstall.ps1'
