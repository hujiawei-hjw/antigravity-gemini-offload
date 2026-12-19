<#
.SYNOPSIS
    Windows 本机官方 Gemini 桌面客户端高质量任务派发、质量门禁与靶向返工工具（v2.0，PowerShell 5.1）。
.DESCRIPTION
    在 v1.0（UI Automation + Win32 目录精确关联 + 完整路径复核 + 互斥锁 + 审批弹窗拦截）基础上，
    新增：
      1. -SpecFile 结构化工单与高精度 Prompt 契约构建；
      2. 默认锁定高质模型 Neon（支持 -AutoSelectModel 自动切回）；
      3. 工作区前后快照与白名单/只读路径防越界拦截（Scope Guard）；
      4. 本地零额度硬性质量门禁（预期产物存在性/大小/占位符扫描、JSON/Python/PS1 语法检查、自定义验收命令）；
      5. 同会话有上限靶向自动返工（默认最多 1 次）；
      6. 离线门禁自检（-Action selftest-gate）。
    严禁自动同意任何审批/授权弹窗，严禁覆盖未发送草稿，严禁在发送状态不明时自动重发。
#>
[CmdletBinding()]
param(
    [ValidateSet('run', 'dispatch', 'watch', 'status', 'clear', 'check', 'selftest-gate')]
    [string]$Action = 'run',

    [string]$Cwd,

    [string]$Prompt,

    [string]$SpecFile,

    [ValidateSet('Json', 'RawText')]
    [string]$ReceiptMode = 'Json',

    [string]$TaskId,

    [string]$DoneFile,

    [string]$Model,

    [string[]]$ContextFiles = @(),

    [string[]]$ExpectedOutputs = @(),

    [string[]]$AllowedWritePaths = @(),

    [string[]]$ReadOnlyPaths = @(),

    [string[]]$Constraints = @(),

    [string[]]$AcceptanceCriteria = @(),

    [string]$VerifyCommand,

    [switch]$ForbidPlaceholders,

    [int]$MinOutputBytes = 1,

    [int]$MaxRetries = 1,

    [switch]$AutoSelectModel,

    [int]$IntervalSeconds = 3,

    [int]$TimeoutSeconds = 600,

    [switch]$RequirePreAttached,

    [switch]$KeepDoneFile,

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName System.Windows.Forms

if (-not ('GeminiWin32Bridge' -as [type])) {
    Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class GeminiWin32Bridge {
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr hWnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, string lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, StringBuilder lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public static string GetWindowTextRaw(IntPtr hWnd) {
        int len = (int)SendMessage(hWnd, 0x000E, IntPtr.Zero, IntPtr.Zero);
        if (len <= 0) return "";
        StringBuilder sb = new StringBuilder(len + 2);
        SendMessage(hWnd, 0x000D, new IntPtr(sb.Capacity), sb);
        return sb.ToString();
    }
}
"@
}

$script:Auto = [Windows.Automation.AutomationElement]
$script:InvokePat = [Windows.Automation.InvokePattern]::Pattern
$script:ValuePat = [Windows.Automation.ValuePattern]::Pattern
$script:TogglePat = [Windows.Automation.TogglePattern]::Pattern
$script:ExpandPat = [Windows.Automation.ExpandCollapsePattern]::Pattern
$script:SelectPat = [Windows.Automation.SelectionItemPattern]::Pattern
$script:WindowPat = [Windows.Automation.WindowPattern]::Pattern
$script:WinCond = New-Object Windows.Automation.PropertyCondition($script:Auto::ControlTypeProperty, [Windows.Automation.ControlType]::Window)

$script:StateDir = Join-Path $env:LOCALAPPDATA 'gemini-task-runner'
$script:StateFile = Join-Path $script:StateDir 'active_task.json'
$script:MutexName = 'Local\GeminiTaskRunnerStateLock'
$script:ApprovalBtnRegex = '^(允许一次|始终允许|仅允许一次|确认授权|允许|同意|拒绝|Allow|Allow once|Always allow|Deny)$'
$script:PermanentBtnRegex = '(始终|总是|永久|always)'
$script:IgnoreDirs = @('.git', 'node_modules', '__pycache__', '.venv', 'venv', '.pytest_cache', '.mypy_cache')
$script:TextExts = @('.py', '.js', '.ts', '.tsx', '.jsx', '.md', '.txt', '.json', '.yaml', '.yml', '.ps1', '.html', '.css', '.csv', '.sql', '.tex', '.toml', '.ini', '.cfg')
$script:PlaceholderRegex = '(\b(TODO|FIXME|TBD|PLACEHOLDER)\b|NotImplementedError|待补充|此处省略|略去其余|省略其余)'

function Write-EventJson {
    param(
        [Parameter(Mandatory = $true)][string]$Event,
        [hashtable]$Data = @{},
        [int]$ExitCode = 0
    )
    $payload = [ordered]@{ event = $Event }
    foreach ($k in $Data.Keys) {
        $payload[$k] = $Data[$k]
    }
    $json = $payload | ConvertTo-Json -Compress -Depth 10
    Write-Output $json
    exit $ExitCode
}

function Sanitize-Text {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    if ($Text -match '^Google 账号') { return '[Google账号入口]' }
    if ($Text -match '@' -or $Text -match '的更多选项') { return '' }
    return [regex]::Replace($Text, '[0-9a-fA-F]{32}', '[REDACTED_HEX32]')
}

function Normalize-FullPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    $p = [System.IO.Path]::GetFullPath($Path)
    if ($p.Length -gt 3) {
        $p = $p.TrimEnd('\', '/')
    }
    return $p
}

function Normalize-RelPath {
    param([string]$Rel)
    if ([string]::IsNullOrWhiteSpace($Rel)) { return '' }
    $r = ($Rel.Trim() -replace '\\', '/')
    while ($r.StartsWith('./')) { $r = $r.Substring(2) }
    return $r.TrimStart('/')
}

function Assert-PlainDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "工作目录不存在：$Path"
    }
    $attr = [System.IO.File]::GetAttributes($Path)
    if (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "拒绝符号链接或重解析点目录：$Path"
    }
    return (Normalize-FullPath $Path)
}

function Resolve-SafeSubPath {
    param(
        [Parameter(Mandatory = $true)][string]$FullCwd,
        [Parameter(Mandatory = $true)][string]$SubPath
    )
    if ([string]::IsNullOrWhiteSpace($SubPath)) { throw '子路径不能为空。' }
    $candidate = if ([System.IO.Path]::IsPathRooted($SubPath)) { $SubPath } else { Join-Path $FullCwd $SubPath }
    $fullTarget = Normalize-FullPath $candidate
    $cwdPrefix = $FullCwd.TrimEnd('\') + '\'
    if ($fullTarget.ToLowerInvariant() -ne $FullCwd.ToLowerInvariant() -and
        -not $fullTarget.ToLowerInvariant().StartsWith($cwdPrefix.ToLowerInvariant())) {
        throw "路径越界，必须位于已授权工作目录内部：$fullTarget"
    }
    return $fullTarget
}

function Resolve-SafeDoneFilePath {
    param(
        [Parameter(Mandatory = $true)][string]$FullCwd,
        [Parameter(Mandatory = $true)][string]$RawDoneFile
    )
    $fullMarker = Resolve-SafeSubPath -FullCwd $FullCwd -SubPath $RawDoneFile
    $parentDir = Normalize-FullPath (Split-Path -Path $fullMarker -Parent)
    [void](Assert-PlainDirectory $parentDir)
    return $fullMarker
}

function Invoke-WithStateLock {
    param([Parameter(Mandatory = $true)][scriptblock]$ScriptBlock)
    if (-not (Test-Path -LiteralPath $script:StateDir)) {
        New-Item -ItemType Directory -Path $script:StateDir -Force | Out-Null
    }
    $mutex = New-Object System.Threading.Mutex($false, $script:MutexName)
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne(10000)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) {
            throw '获取状态互斥锁超时，可能有其他任务派发实例正在运行。'
        }
        & $ScriptBlock
    } finally {
        if ($acquired) {
            try { $mutex.ReleaseMutex() } catch {}
        }
        $mutex.Dispose()
    }
}

function Convert-ToOrderedMap {
    param($Obj)
    $map = [ordered]@{}
    if ($null -eq $Obj) { return $map }
    if ($Obj -is [System.Collections.IDictionary]) {
        foreach ($k in $Obj.Keys) { $map[$k] = $Obj[$k] }
    } else {
        foreach ($prop in $Obj.PSObject.Properties) {
            $map[$prop.Name] = $prop.Value
        }
    }
    return $map
}

function Load-ActiveTask {
    if (-not (Test-Path -LiteralPath $script:StateFile)) {
        return $null
    }
    $raw = Get-Content -LiteralPath $script:StateFile -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw '活跃任务状态文件为空，请先核实 Gemini 客户端与状态文件。'
    }
    $data = $raw | ConvertFrom-Json
    if (-not $data.task_id) {
        throw '活跃任务状态损坏（缺少 task_id），请先核实 Gemini 客户端。'
    }
    return (Convert-ToOrderedMap $data)
}

function Save-ActiveTask {
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Task)
    if (-not (Test-Path -LiteralPath $script:StateDir)) {
        New-Item -ItemType Directory -Path $script:StateDir -Force | Out-Null
    }
    $tmp = Join-Path $script:StateDir ("active_task.{0}.tmp" -f ([guid]::NewGuid().ToString('N')))
    $json = $Task | ConvertTo-Json -Depth 10
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $json, $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $script:StateFile -Force
}

function Clear-ActiveTaskFile {
    if (Test-Path -LiteralPath $script:StateFile) {
        Remove-Item -LiteralPath $script:StateFile -Force
    }
}

function Merge-SpecOptions {
    param(
        [hashtable]$BoundParams
    )
    $cfg = [ordered]@{
        prompt              = $Prompt
        receipt_mode        = $ReceiptMode
        task_id             = $TaskId
        done_file           = $DoneFile
        model               = $Model
        context_files       = @($ContextFiles)
        expected_outputs    = @($ExpectedOutputs)
        allowed_write_paths = @($AllowedWritePaths)
        read_only_paths     = @($ReadOnlyPaths)
        constraints         = @($Constraints)
        acceptance_criteria = @($AcceptanceCriteria)
        verify_command      = $VerifyCommand
        forbid_placeholders = [bool]$ForbidPlaceholders
        min_output_bytes    = $MinOutputBytes
        max_retries         = $MaxRetries
        auto_select_model   = [bool]$AutoSelectModel
        keep_done_file      = [bool]$KeepDoneFile
    }

    if (-not [string]::IsNullOrWhiteSpace($SpecFile)) {
        if (-not (Test-Path -LiteralPath $SpecFile -PathType Leaf)) {
            throw "SpecFile 不存在：$SpecFile"
        }
        $specRaw = Get-Content -LiteralPath $SpecFile -Raw -Encoding UTF8
        $specMap = Convert-ToOrderedMap ($specRaw | ConvertFrom-Json)

        if (-not $BoundParams.ContainsKey('Prompt') -and $specMap.Contains('prompt')) { $cfg['prompt'] = [string]$specMap['prompt'] }
        if (-not $BoundParams.ContainsKey('ReceiptMode') -and $specMap.Contains('receipt_mode')) { $cfg['receipt_mode'] = [string]$specMap['receipt_mode'] }
        if (-not $BoundParams.ContainsKey('TaskId') -and $specMap.Contains('task_id')) { $cfg['task_id'] = [string]$specMap['task_id'] }
        if (-not $BoundParams.ContainsKey('DoneFile') -and $specMap.Contains('done_file')) { $cfg['done_file'] = [string]$specMap['done_file'] }
        if (-not $BoundParams.ContainsKey('Model') -and $specMap.Contains('model')) { $cfg['model'] = [string]$specMap['model'] }
        if (-not $BoundParams.ContainsKey('ContextFiles') -and $specMap.Contains('context_files')) { $cfg['context_files'] = @($specMap['context_files'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('ExpectedOutputs') -and $specMap.Contains('expected_outputs')) { $cfg['expected_outputs'] = @($specMap['expected_outputs'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('AllowedWritePaths') -and $specMap.Contains('allowed_write_paths')) { $cfg['allowed_write_paths'] = @($specMap['allowed_write_paths'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('ReadOnlyPaths') -and $specMap.Contains('read_only_paths')) { $cfg['read_only_paths'] = @($specMap['read_only_paths'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('Constraints') -and $specMap.Contains('constraints')) { $cfg['constraints'] = @($specMap['constraints'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('AcceptanceCriteria') -and $specMap.Contains('acceptance_criteria')) { $cfg['acceptance_criteria'] = @($specMap['acceptance_criteria'] | ForEach-Object { [string]$_ }) }
        if (-not $BoundParams.ContainsKey('VerifyCommand') -and $specMap.Contains('verify_command')) { $cfg['verify_command'] = [string]$specMap['verify_command'] }
        if (-not $BoundParams.ContainsKey('ForbidPlaceholders') -and $specMap.Contains('forbid_placeholders')) { $cfg['forbid_placeholders'] = [bool]$specMap['forbid_placeholders'] }
        if (-not $BoundParams.ContainsKey('MinOutputBytes') -and $specMap.Contains('min_output_bytes')) { $cfg['min_output_bytes'] = [int]$specMap['min_output_bytes'] }
        if (-not $BoundParams.ContainsKey('MaxRetries') -and $specMap.Contains('max_retries')) { $cfg['max_retries'] = [int]$specMap['max_retries'] }
        if (-not $BoundParams.ContainsKey('AutoSelectModel') -and $specMap.Contains('auto_select_model')) { $cfg['auto_select_model'] = [bool]$specMap['auto_select_model'] }
        if (-not $BoundParams.ContainsKey('KeepDoneFile') -and $specMap.Contains('keep_done_file')) { $cfg['keep_done_file'] = [bool]$specMap['keep_done_file'] }
    }

    # 若指定了 ExpectedOutputs 但未指定 AllowedWritePaths，默认以 ExpectedOutputs 作为写入白名单防越界
    if ($cfg['allowed_write_paths'].Count -eq 0 -and $cfg['expected_outputs'].Count -gt 0) {
        $cfg['allowed_write_paths'] = @($cfg['expected_outputs'])
    }

    # Json 模式默认锁定高质档位 Neon 并允许自动切换（除非显式传入 '*'）
    if ($cfg['receipt_mode'] -eq 'Json') {
        if ([string]::IsNullOrWhiteSpace($cfg['model'])) {
            $cfg['model'] = 'Neon'
            $cfg['auto_select_model'] = $true
        } elseif ($cfg['model'] -eq '*') {
            $cfg['model'] = ''
        }
    }

    return $cfg
}

function Get-FileSha256Safe {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    try {
        return (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash
    } catch {
        return ''
    }
}

function Get-WorkspaceSnapshot {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$TargetHintPaths = @()
    )
    $normRoot = Normalize-FullPath $Root
    $prefixLen = $normRoot.Length + 1
    $files = [ordered]@{}
    $truncated = $false
    $maxFiles = 5000

    $queue = New-Object System.Collections.Generic.Queue[string]
    $queue.Enqueue($normRoot)
    $count = 0

    while ($queue.Count -gt 0 -and -not $truncated) {
        $dir = $queue.Dequeue()
        try {
            $subDirs = [System.IO.Directory]::GetDirectories($dir)
            foreach ($sd in $subDirs) {
                $leaf = Split-Path -Path $sd -Leaf
                if ($leaf -in $script:IgnoreDirs) { continue }
                $attr = [System.IO.File]::GetAttributes($sd)
                if (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                $queue.Enqueue($sd)
            }
            $dirFiles = [System.IO.Directory]::GetFiles($dir)
            foreach ($f in $dirFiles) {
                $leaf = Split-Path -Path $f -Leaf
                if ($leaf -like '.gemini-task-done-*.json') { continue }
                $count++
                if ($count -gt $maxFiles) {
                    $truncated = $true
                    break
                }
                $rel = Normalize-RelPath ($f.Substring($prefixLen))
                $fi = New-Object System.IO.FileInfo($f)
                $files[$rel.ToLowerInvariant()] = [ordered]@{
                    rel    = $rel
                    length = $fi.Length
                    sha256 = (Get-FileSha256Safe $f)
                }
            }
        } catch {}
    }

    if ($truncated -and $TargetHintPaths.Count -gt 0) {
        foreach ($hp in $TargetHintPaths) {
            if ($hp -match '[\*\?]') { continue }
            $abs = Join-Path $normRoot ($hp -replace '/', '\')
            if (Test-Path -LiteralPath $abs -PathType Leaf) {
                $rel = Normalize-RelPath $hp
                $fi = New-Object System.IO.FileInfo($abs)
                $files[$rel.ToLowerInvariant()] = [ordered]@{
                    rel    = $rel
                    length = $fi.Length
                    sha256 = (Get-FileSha256Safe $abs)
                }
            }
        }
    }

    return [ordered]@{
        truncated = $truncated
        count     = $files.Count
        files     = $files
    }
}

function Compare-WorkspaceSnapshot {
    param(
        [Parameter(Mandatory = $true)]$Before,
        [Parameter(Mandatory = $true)]$After
    )
    $bFiles = $Before['files']
    $aFiles = $After['files']
    $created = New-Object System.Collections.Generic.List[string]
    $modified = New-Object System.Collections.Generic.List[string]
    $deleted = New-Object System.Collections.Generic.List[string]

    foreach ($k in $aFiles.Keys) {
        if (-not $bFiles.Contains($k)) {
            $created.Add($aFiles[$k]['rel'])
        } else {
            $bf = $bFiles[$k]
            $af = $aFiles[$k]
            if ($bf['length'] -ne $af['length'] -or $bf['sha256'] -ne $af['sha256']) {
                $modified.Add($af['rel'])
            }
        }
    }
    foreach ($k in $bFiles.Keys) {
        if (-not $aFiles.Contains($k)) {
            $deleted.Add($bFiles[$k]['rel'])
        }
    }

    return [ordered]@{
        created            = $created.ToArray()
        modified           = $modified.ToArray()
        deleted            = $deleted.ToArray()
        snapshot_truncated = ([bool]$Before['truncated'] -or [bool]$After['truncated'])
    }
}

function Test-PathMatchesAny {
    param(
        [Parameter(Mandatory = $true)][string]$RelPath,
        [string[]]$Patterns = @()
    )
    $normRel = (Normalize-RelPath $RelPath).ToLowerInvariant()
    foreach ($pat in $Patterns) {
        if ([string]::IsNullOrWhiteSpace($pat)) { continue }
        $normPat = (Normalize-RelPath $pat).ToLowerInvariant()
        if ($normPat.EndsWith('/')) {
            if ($normRel.StartsWith($normPat)) { return $true }
        } elseif ($normRel -eq $normPat -or $normRel -like $normPat) {
            return $true
        }
    }
    return $false
}

function Invoke-QualityGate {
    param(
        [Parameter(Mandatory = $true)][string]$FullCwd,
        [Parameter(Mandatory = $true)]$Diff,
        [string[]]$ExpectedOutputs = @(),
        [string[]]$AllowedWritePaths = @(),
        [string[]]$ReadOnlyPaths = @(),
        [bool]$CheckPlaceholders = $false,
        [int]$MinBytes = 1,
        [string]$VerifyCmd = ''
    )
    $failures = New-Object System.Collections.Generic.List[string]
    $checks = New-Object System.Collections.Generic.List[object]

    # 1. Scope Guard
    $scopeFails = New-Object System.Collections.Generic.List[string]
    $allChanged = @()
    $allChanged += @($Diff['created'])
    $allChanged += @($Diff['modified'])
    $allChanged += @($Diff['deleted'])
    foreach ($rel in ($allChanged | Select-Object -Unique)) {
        if ($ReadOnlyPaths.Count -gt 0 -and (Test-PathMatchesAny -RelPath $rel -Patterns $ReadOnlyPaths)) {
            $msg = "只读保护文件被修改或删除：$rel"
            $scopeFails.Add($msg)
            $failures.Add($msg)
        } elseif ($AllowedWritePaths.Count -gt 0 -and (-not (Test-PathMatchesAny -RelPath $rel -Patterns $AllowedWritePaths))) {
            $msg = "越界改动了白名单之外的文件：$rel"
            $scopeFails.Add($msg)
            $failures.Add($msg)
        }
    }
    $checks.Add([ordered]@{ name = 'scope_guard'; passed = ($scopeFails.Count -eq 0); details = $scopeFails.ToArray() })

    # 2. Expected Outputs & Placeholders
    $outFails = New-Object System.Collections.Generic.List[string]
    foreach ($exp in $ExpectedOutputs) {
        $relExp = Normalize-RelPath $exp
        $absExp = Resolve-SafeSubPath -FullCwd $FullCwd -SubPath $relExp
        if (-not (Test-Path -LiteralPath $absExp)) {
            $msg = "缺少预期产物文件：$relExp"
            $outFails.Add($msg); $failures.Add($msg); continue
        }
        $attr = [System.IO.File]::GetAttributes($absExp)
        if (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0 -or ($attr -band [System.IO.FileAttributes]::Directory) -ne 0) {
            $msg = "预期产物不是普通文件：$relExp"
            $outFails.Add($msg); $failures.Add($msg); continue
        }
        $len = (Get-Item -LiteralPath $absExp).Length
        if ($len -lt $MinBytes) {
            $msg = "预期产物文件过小或为空：$relExp（$len 字节 < $MinBytes 字节）"
            $outFails.Add($msg); $failures.Add($msg); continue
        }
        if ($CheckPlaceholders) {
            $ext = ([System.IO.Path]::GetExtension($absExp)).ToLowerInvariant()
            if ($ext -in $script:TextExts) {
                $txt = Get-Content -LiteralPath $absExp -Raw -Encoding UTF8
                if ($txt -match $script:PlaceholderRegex) {
                    $hit = $Matches[0]
                    $msg = "预期产物包含未完成占位符「$hit」：$relExp"
                    $outFails.Add($msg); $failures.Add($msg)
                }
            }
        }
    }
    $checks.Add([ordered]@{ name = 'expected_outputs'; passed = ($outFails.Count -eq 0); details = $outFails.ToArray() })

    # 3. Built-in Syntax Checks (.json / .py / .ps1)
    $synFails = New-Object System.Collections.Generic.List[string]
    $synTargets = New-Object System.Collections.Generic.List[string]
    foreach ($p in $ExpectedOutputs) { $synTargets.Add((Normalize-RelPath $p)) }
    foreach ($p in $Diff['created']) { $synTargets.Add((Normalize-RelPath $p)) }
    foreach ($p in $Diff['modified']) { $synTargets.Add((Normalize-RelPath $p)) }

    $hasPy = [bool](Get-Command py -ErrorAction SilentlyContinue)
    $hasPython = [bool](Get-Command python -ErrorAction SilentlyContinue)

    foreach ($rel in ($synTargets | Select-Object -Unique)) {
        $abs = Join-Path $FullCwd ($rel -replace '/', '\')
        if (-not (Test-Path -LiteralPath $abs -PathType Leaf)) { continue }
        $ext = ([System.IO.Path]::GetExtension($abs)).ToLowerInvariant()
        if ($ext -eq '.json') {
            try {
                $j = Get-Content -LiteralPath $abs -Raw -Encoding UTF8
                [void]($j | ConvertFrom-Json)
            } catch {
                $msg = "JSON 语法错误（$rel）：$($_.Exception.Message)"
                $synFails.Add($msg); $failures.Add($msg)
            }
        } elseif ($ext -eq '.py') {
            if ($hasPy -or $hasPython) {
                $prevEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    $pyOut = if ($hasPy) { (& py -3 -m py_compile $abs 2>&1) } else { (& python -m py_compile $abs 2>&1) }
                    $pyExit = $LASTEXITCODE
                } finally {
                    $ErrorActionPreference = $prevEap
                }
                if ($pyExit -ne 0) {
                    $errStr = (($pyOut | Out-String).Trim())
                    if ($errStr.Length -gt 400) { $errStr = $errStr.Substring(0, 400) }
                    $msg = "Python 语法检查失败（$rel）：$errStr"
                    $synFails.Add($msg); $failures.Add($msg)
                }
            }
        } elseif ($ext -eq '.ps1') {
            $tokens = $null
            $parseErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($abs, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                $msg = "PowerShell 语法错误（$rel）：$($parseErrors[0].Message)"
                $synFails.Add($msg); $failures.Add($msg)
            }
        }
    }
    $checks.Add([ordered]@{ name = 'syntax_check'; passed = ($synFails.Count -eq 0); details = $synFails.ToArray() })

    # 4. Custom VerifyCommand
    if (-not [string]::IsNullOrWhiteSpace($VerifyCmd)) {
        $vFails = New-Object System.Collections.Generic.List[string]
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        Push-Location -LiteralPath $FullCwd
        try {
            $cmdOut = (& powershell.exe -NoProfile -Command $VerifyCmd 2>&1 | Out-String).Trim()
            $cmdExit = $LASTEXITCODE
        } finally {
            Pop-Location
            $ErrorActionPreference = $prevEap
        }
        if ($cmdOut.Length -gt 1500) { $cmdOut = $cmdOut.Substring(0, 1500) + ' ...[truncated]' }
        if ($cmdExit -ne 0) {
            $msg = "自定义验收命令失败（退出码=$cmdExit）：$cmdOut"
            $vFails.Add($msg); $failures.Add($msg)
        }
        $checks.Add([ordered]@{ name = 'verify_command'; passed = ($vFails.Count -eq 0); exit_code = $cmdExit; output = (Sanitize-Text $cmdOut) })
    }

    return [ordered]@{
        passed   = ($failures.Count -eq 0)
        failures = $failures.ToArray()
        checks   = $checks.ToArray()
    }
}

function Build-ContractPrompt {
    param(
        [Parameter(Mandatory = $true)][string]$FullCwd,
        [Parameter(Mandatory = $true)][string]$TaskIdVal,
        [Parameter(Mandatory = $true)][string]$MarkerPath,
        [Parameter(Mandatory = $true)]$Cfg
    )
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("【已授权工作目录】$FullCwd")
    [void]$sb.AppendLine("【任务编号】$TaskIdVal")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('【核心目标】')
    [void]$sb.AppendLine($Cfg['prompt'].Trim())

    if ($Cfg['context_files'].Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('【必读参考文件（请先读取并遵循其约定）】')
        foreach ($cf in $Cfg['context_files']) { [void]$sb.AppendLine("- $cf") }
    }
    if ($Cfg['expected_outputs'].Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('【预期产物文件】')
        foreach ($eo in $Cfg['expected_outputs']) { [void]$sb.AppendLine("- $eo") }
    }
    if ($Cfg['allowed_write_paths'].Count -gt 0 -or $Cfg['read_only_paths'].Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('【写入范围红线】')
        if ($Cfg['allowed_write_paths'].Count -gt 0) {
            [void]$sb.AppendLine('- 仅允许创建或修改以下文件：' + ($Cfg['allowed_write_paths'] -join ', '))
        }
        if ($Cfg['read_only_paths'].Count -gt 0) {
            [void]$sb.AppendLine('- 严禁修改或删除以下只读文件：' + ($Cfg['read_only_paths'] -join ', '))
        }
    }
    if ($Cfg['constraints'].Count -gt 0 -or $Cfg['forbid_placeholders']) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('【质量约束】')
        foreach ($c in $Cfg['constraints']) { [void]$sb.AppendLine("- $c") }
        if ($Cfg['forbid_placeholders']) {
            [void]$sb.AppendLine('- 严禁在产出中保留 TODO、FIXME、TBD、NotImplementedError、待补充、此处省略 等未完成占位符。')
        }
    }
    if ($Cfg['acceptance_criteria'].Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('【验收标准（写回执前逐条自查）】')
        foreach ($ac in $Cfg['acceptance_criteria']) { [void]$sb.AppendLine("- $ac") }
    }

    $sampleJson = "{`"ok`":true,`"task_id`":`"$TaskIdVal`",`"summary`":`"简短总结`",`"outputs`":[]}"
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine("【完成回执】工作结束后，把有效的 UTF-8 JSON 写到 $MarkerPath ，只在任务成功且自查全部通过时使用 $sampleJson ，失败时写入 ok 为 false、同一 task_id 和 error 字段说明原因。不要把回执 JSON 之外的内容写进该文件；仅操作已授权的工作目录。写入回执文件后请立刻用一句话结束回复，不要再调用任何工具。")
    return $sb.ToString().Trim()
}

function Build-ReworkPrompt {
    param(
        [Parameter(Mandatory = $true)][string]$BaseTaskId,
        [Parameter(Mandatory = $true)][string]$RetryTaskId,
        [Parameter(Mandatory = $true)][string]$NewMarkerPath,
        [Parameter(Mandatory = $true)][string[]]$Failures,
        [string[]]$AllowedWritePaths = @(),
        [string[]]$ReadOnlyPaths = @()
    )
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("【自动质检未通过，需要精准修复】原任务编号：$BaseTaskId | 返工编号：$RetryTaskId")
    [void]$sb.AppendLine('本地自动质量门禁发现以下具体问题，请逐项修复：')
    $idx = 1
    foreach ($f in $Failures) {
        [void]$sb.AppendLine("$idx. $f")
        $idx++
    }
    if ($AllowedWritePaths.Count -gt 0) {
        [void]$sb.AppendLine('【写入范围红线】仅允许修改：' + ($AllowedWritePaths -join ', '))
    }
    if ($ReadOnlyPaths.Count -gt 0) {
        [void]$sb.AppendLine('【只读禁止改动】' + ($ReadOnlyPaths -join ', '))
    }
    $sampleJson = "{`"ok`":true,`"task_id`":`"$RetryTaskId`",`"summary`":`"已修复问题`",`"outputs`":[]}"
    [void]$sb.AppendLine("修复并自查通过后，将新的 UTF-8 JSON 回执写入 $NewMarkerPath ，内容格式为 $sampleJson （task_id 必须为 `"$RetryTaskId`"`）。写入回执文件后请立刻用一句话结束回复，不要再调用任何工具。")
    return $sb.ToString().Trim()
}

function Get-GeminiMainWindow {
    param([switch]$RestoreIfMinimized)
    $apps = @(Get-Process Gemini -ErrorAction SilentlyContinue | Where-Object {
        $_.MainWindowHandle -ne 0 -and $_.Path -like "$env:LOCALAPPDATA\Google\Gemini\*"
    })
    if ($apps.Count -ne 1) {
        throw "请打开官方 Gemini Windows 客户端，登录后只保留一个主窗口（当前检测到 $($apps.Count) 个）。"
    }
    $proc = $apps[0]
    $hwnd = $proc.MainWindowHandle
    $win = $script:Auto::FromHandle($hwnd)
    if ($RestoreIfMinimized) {
        try {
            $wp = $win.GetCurrentPattern($script:WindowPat)
            if ($wp.Current.WindowVisualState -eq 'Minimized') {
                try { $wp.SetWindowVisualState([Windows.Automation.WindowVisualState]::Normal) } catch {}
                Start-Sleep -Milliseconds 500
                if ($wp.Current.WindowVisualState -eq 'Minimized' -or $win.Current.BoundingRectangle.IsEmpty) {
                    [void][GeminiWin32Bridge]::ShowWindow($hwnd, 9)
                }
                Start-Sleep -Milliseconds 1500
            }
        } catch {}
    }
    return [pscustomobject]@{
        Process = $proc
        Pid     = $proc.Id
        Hwnd    = $hwnd
        Element = $win
    }
}

function Find-ApprovalOrModal {
    param([Parameter(Mandatory = $true)]$WinInfo)
    $w = $WinInfo.Element
    $mainHwndInt = $WinInfo.Hwnd.ToInt64()

    $childWins = $w.FindAll([Windows.Automation.TreeScope]::Children, $script:WinCond)
    if ($childWins.Count -gt 0) {
        $cw = $childWins[0]
        return [ordered]@{
            kind         = 'modal_child_window'
            window_title = (Sanitize-Text $cw.Current.Name)
            window_class = $cw.Current.ClassName
            buttons      = @()
            context      = @()
        }
    }

    $items = $w.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    $btns = @($items | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' })
    $apprBtns = @($btns | Where-Object { $_.Current.Name -match $script:ApprovalBtnRegex })
    if ($apprBtns.Count -gt 0) {
        $btnNames = @($apprBtns | ForEach-Object { $_.Current.Name } | Select-Object -Unique)
        $hasPermanent = [bool]($btnNames | Where-Object { $_ -match $script:PermanentBtnRegex })
        $ctx = @($items | Where-Object { $_.Current.ControlType.ProgrammaticName -in @('ControlType.Text', 'ControlType.Button') } |
            ForEach-Object { Sanitize-Text $_.Current.Name } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Last 25)
        return [ordered]@{
            kind          = 'approval_buttons'
            window_title  = 'Gemini'
            buttons       = $btnNames
            has_permanent = $hasPermanent
            context       = $ctx
        }
    }

    $geminiPids = @(Get-Process -Name 'Gemini*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $topWins = $script:Auto::RootElement.FindAll([Windows.Automation.TreeScope]::Children, [Windows.Automation.Condition]::TrueCondition)
    foreach ($tw in $topWins) {
        if ($tw.Current.ProcessId -in $geminiPids -and ([int64]$tw.Current.NativeWindowHandle) -ne $mainHwndInt) {
            $rect = $tw.Current.BoundingRectangle
            if (-not $rect.IsEmpty -and $rect.Width -gt 200 -and $rect.Height -gt 40) {
                return [ordered]@{
                    kind         = 'extra_top_window'
                    window_title = (Sanitize-Text $tw.Current.Name)
                    window_class = $tw.Current.ClassName
                    buttons      = @()
                    context      = @()
                }
            }
        }
    }
    return $null
}

function Read-GeminiWindowState {
    param([Parameter(Mandatory = $true)]$WinInfo)
    $w = $WinInfo.Element
    $items = $w.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    if ($items.Count -lt 20) {
        Start-Sleep -Milliseconds 1200
        $items = $w.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    }

    $names = @($items | ForEach-Object { $_.Current.Name })
    $hasAccount = [bool]($names -match '^Google 账号')
    $hasNewChat = ($names -contains '发起新对话')
    $hasSignIn = [bool]($names -match '^(登录|Sign in)$')

    $editList = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Edit' -and $_.Current.Name -eq '为 Gemini 输入提示'
    })
    $editElem = if ($editList.Count -eq 1) { $editList[0] } else { $null }
    $editVal = ''
    $editClass = ''
    if ($editElem) {
        $editClass = $editElem.Current.ClassName
        try { $editVal = $editElem.GetCurrentPattern($script:ValuePat).Current.Value } catch {}
    }

    $taskBtns = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $_.Current.Name -eq '任务'
    })
    $taskBtn = if ($taskBtns.Count -eq 1) { $taskBtns[0] } else { $null }
    $taskToggleState = $null
    if ($taskBtn) {
        try { $taskToggleState = $taskBtn.GetCurrentPattern($script:TogglePat).Current.ToggleState.ToString() } catch {}
    }

    $folderChips = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $_.Current.ClassName -match '\bfolder-chip\b'
    })
    $folderChip = if ($folderChips.Count -eq 1) { $folderChips[0] } else { $null }

    $modelName = $null
    $modeBtn = $null
    foreach ($it in $items) {
        if ($it.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $it.Current.Name -match '打开模式选择器') {
            $modeBtn = $it
            if ($it.Current.Name -match '当前模式为\u201c(.+?)\u201d') {
                $modelName = $Matches[1]
            }
            break
        }
    }

    $sendBtns = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $_.Current.Name -eq '发送' -and $_.Current.IsEnabled
    })
    $stopBtns = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $_.Current.Name -in @('停止回答', '停止生成') -and $_.Current.IsEnabled
    })
    $newChatCtrls = @($items | Where-Object {
        $_.Current.Name -eq '发起新对话' -and $_.Current.ControlType.ProgrammaticName -in @('ControlType.Hyperlink', 'ControlType.Button') -and $_.Current.IsEnabled
    })
    $extraRemoveBtns = @($items | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and
        $_.Current.Name -match '^移除' -and
        $_.Current.Name -ne '移除附加的文件夹'
    })

    return [pscustomobject]@{
        Items             = $items
        Names             = $names
        HasGoogleAccount  = $hasAccount
        HasNewChat        = $hasNewChat
        HasSignInButton   = $hasSignIn
        IsLoggedInUi      = (-not $hasSignIn) -and ($hasAccount -or ($hasNewChat -and ($null -ne $editElem)))
        NewChatControl    = if ($newChatCtrls.Count -ge 1) { $newChatCtrls[0] } else { $null }
        EditElement       = $editElem
        EditValueRaw      = $editVal
        EditValueTrim     = $editVal.Trim()
        EditClass         = $editClass
        IsEditorBlank     = ($editClass -match '\bql-blank\b') -or ($editVal.Trim() -in @('问问 Gemini', '描述任务', '接着提问', ''))
        TaskButton        = $taskBtn
        TaskToggleState   = $taskToggleState
        FolderChip        = $folderChip
        FolderChipName    = if ($folderChip) { $folderChip.Current.Name } else { $null }
        FolderChipClass   = if ($folderChip) { $folderChip.Current.ClassName } else { $null }
        FolderChipCount   = $folderChips.Count
        Model             = $modelName
        ModeButton        = $modeBtn
        SendButton        = if ($sendBtns.Count -eq 1) { $sendBtns[0] } else { $null }
        SendButtonCount   = $sendBtns.Count
        StopButton        = if ($stopBtns.Count -eq 1) { $stopBtns[0] } else { $null }
        HasSend           = ($names -contains '发送')
        HasStop           = ($names -contains '停止回答' -or $names -contains '停止生成')
        HasCopyPrompt     = ($names -contains '复制提示')
        ExtraAttachments  = $extraRemoveBtns.Count
    }
}

function Test-ModelMatches {
    param(
        [string]$Actual,
        [string]$Expected
    )
    if ([string]::IsNullOrWhiteSpace($Expected) -or $Expected -eq '*') { return $true }
    if ([string]::IsNullOrWhiteSpace($Actual)) { return $false }
    if ($Actual -eq $Expected) { return $true }
    if ($Expected -eq 'Neon' -and $Actual -match '^Neon(\s|$)') { return $true }
    return $false
}

function Wait-GeminiTurnIdle {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [int]$MaxWaitSeconds = 45
    )
    for ($i = 0; $i -lt $MaxWaitSeconds; $i++) {
        $appr = Find-ApprovalOrModal $WinInfo
        if ($appr) {
            return [pscustomobject]@{ Status = 'APPROVAL'; Approval = $appr }
        }
        $st = Read-GeminiWindowState $WinInfo
        if (-not $st.HasStop) {
            return [pscustomobject]@{ Status = 'IDLE'; Approval = $null }
        }
        Start-Sleep -Seconds 1
    }
    return [pscustomobject]@{ Status = 'STILL_BUSY'; Approval = $null }
}

function Wait-OrStopOwnTurn {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [Parameter(Mandatory = $true)][string]$ExpectedCwd,
        [int]$GraceSeconds = 10
    )
    $idle = Wait-GeminiTurnIdle -WinInfo $WinInfo -MaxWaitSeconds $GraceSeconds
    if ($idle.Status -ne 'STILL_BUSY') { return $idle }

    $appr = Find-ApprovalOrModal $WinInfo
    if ($appr) { return [pscustomobject]@{ Status = 'APPROVAL'; Approval = $appr } }

    $st = Read-GeminiWindowState $WinInfo
    $leaf = Split-Path -Path (Normalize-FullPath $ExpectedCwd) -Leaf
    # 三重归属断言：仅当界面芯片精确指向本任务目录、无审批且存在唯一停止按钮时才安全结束冗长收尾
    if ($st.FolderChipClass -eq 'folder-chip has-selection' -and $st.FolderChipName -eq $leaf -and $null -ne $st.StopButton) {
        try {
            $st.StopButton.GetCurrentPattern($script:InvokePat).Invoke()
        } catch {}
        for ($i = 0; $i -lt 12; $i++) {
            Start-Sleep -Milliseconds 500
            $st2 = Read-GeminiWindowState $WinInfo
            if (-not $st2.HasStop) {
                return [pscustomobject]@{ Status = 'IDLE'; Approval = $null }
            }
        }
    }
    return [pscustomobject]@{ Status = 'STILL_BUSY'; Approval = $null }
}

function Ensure-GeminiModel {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [string]$TargetModel,
        [bool]$AllowAutoSwitch
    )
    if ([string]::IsNullOrWhiteSpace($TargetModel) -or $TargetModel -eq '*') { return }
    $st = Read-GeminiWindowState $WinInfo
    if (Test-ModelMatches -Actual $st.Model -Expected $TargetModel) { return }
    if (-not $AllowAutoSwitch) {
        throw "指定模型为「$TargetModel」，当前客户端为「$($st.Model)」，已停止发送。"
    }
    if (-not $st.ModeButton) {
        throw "未找到模式选择器按钮，无法切换到模型「$TargetModel」。"
    }
    $ep = $st.ModeButton.GetCurrentPattern($script:ExpandPat)
    $ep.Expand()
    try {
        Start-Sleep -Milliseconds 700
        $items = $WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
        $radios = @($items | Where-Object {
            $_.Current.ControlType.ProgrammaticName -eq 'ControlType.RadioButton' -and
            $_.Current.Name -match [regex]::Escape($TargetModel)
        })
        if ($radios.Count -ne 1) {
            throw "未在模式选择器中找到唯一包含「$TargetModel」的选项（数量=$($radios.Count)）。"
        }
        try {
            $radios[0].GetCurrentPattern($script:SelectPat).Select()
        } catch {
            $radios[0].GetCurrentPattern($script:InvokePat).Invoke()
        }
        Start-Sleep -Milliseconds 800
    } finally {
        try {
            if ($ep.Current.ExpandCollapseState -eq 'Expanded') { $ep.Collapse() }
        } catch {}
    }
    $st2 = Read-GeminiWindowState $WinInfo
    if (-not (Test-ModelMatches -Actual $st2.Model -Expected $TargetModel)) {
        throw "自动切换模型后校验失败：期望「$TargetModel」，实际「$($st2.Model)」。"
    }
}

function Test-SelectedFolderFullPath {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [Parameter(Mandatory = $true)][string]$ExpectedFullPath
    )
    $normExpected = Normalize-FullPath $ExpectedFullPath
    $leaf = Split-Path -Path $normExpected -Leaf
    $st = Read-GeminiWindowState $WinInfo
    if ($st.FolderChipCount -ne 1 -or -not $st.FolderChip) {
        return [pscustomobject]@{ Matched = $false; Reason = "未找到唯一 folder-chip 控件（数量=$($st.FolderChipCount)）。"; SelectedPath = $null }
    }
    if ($st.FolderChipClass -ne 'folder-chip has-selection' -or $st.FolderChipName -ne $leaf) {
        return [pscustomobject]@{ Matched = $false; Reason = "文件夹芯片未选中目标简称（Name=$($st.FolderChipName), Class=$($st.FolderChipClass)）。"; SelectedPath = $null }
    }

    $ep = $st.FolderChip.GetCurrentPattern($script:ExpandPat)
    $ep.Expand()
    try {
        Start-Sleep -Milliseconds 700
        $items = $WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
        $listItems = @($items | Where-Object {
            $_.Current.ControlType.ProgrammaticName -eq 'ControlType.ListItem' -and $_.Current.ClassName -match 'folder-menu-item'
        })
        $selected = @()
        foreach ($li in $listItems) {
            $isSel = $false
            try { $isSel = $li.GetCurrentPattern($script:SelectPat).Current.IsSelected } catch {}
            if ($isSel) { $selected += $li }
        }
        if ($selected.Count -ne 1) {
            return [pscustomobject]@{ Matched = $false; Reason = "已选文件夹条目不唯一（数量=$($selected.Count)）。"; SelectedPath = $null }
        }
        $selName = $selected[0].Current.Name.Trim()
        $prefix = "$leaf "
        if (-not $selName.StartsWith($prefix)) {
            return [pscustomobject]@{ Matched = $false; Reason = "选中条目格式不匹配：$selName"; SelectedPath = $selName }
        }
        $actualPathRaw = $selName.Substring($prefix.Length).Trim()
        $actualNorm = $actualPathRaw
        if ($actualPathRaw -match '^[A-Za-z]:\\') {
            $actualNorm = Normalize-FullPath $actualPathRaw
        }
        if ($actualNorm.ToLowerInvariant() -ne $normExpected.ToLowerInvariant()) {
            return [pscustomobject]@{ Matched = $false; Reason = "完整路径不匹配（实际=$actualNorm，期望=$normExpected）。"; SelectedPath = $actualNorm }
        }
        return [pscustomobject]@{ Matched = $true; Reason = 'OK'; SelectedPath = $actualNorm }
    } finally {
        try { $ep.Collapse() } catch {}
        Start-Sleep -Milliseconds 250
    }
}

function Assert-TaskFolderAndBlankDraft {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$WinInfo,
        [bool]$VerifyFullPath = $true
    )
    $appr = Find-ApprovalOrModal $WinInfo
    if ($appr) { throw '检测到待审批或模态弹窗，停止操作。' }
    $st = Read-GeminiWindowState $WinInfo
    if (-not $st.IsLoggedInUi) {
        throw '未识别中文版已登录主界面，请检查登录、语言和弹窗。'
    }
    if ($st.HasStop) { throw '检测到正在生成中的回答，停止操作。' }
    if ($st.HasSend -or $st.HasCopyPrompt -or -not $st.IsEditorBlank -or $st.EditValueTrim -notin @('描述任务', '')) {
        throw "当前不是空白任务草稿状态（Edit='$($st.EditValueTrim)'，HasSend=$($st.HasSend)，HasCopyPrompt=$($st.HasCopyPrompt)）。"
    }
    if ($st.TaskToggleState -ne 'On') {
        throw "当前未处于任务模式（ToggleState=$($st.TaskToggleState)）。"
    }
    if ($st.ExtraAttachments -gt 0) {
        throw "检测到除文件夹外的额外附件（数量=$($st.ExtraAttachments)），请先清空。"
    }
    if ($VerifyFullPath) {
        $check = Test-SelectedFolderFullPath -WinInfo $WinInfo -ExpectedFullPath $Path
        if (-not $check.Matched) {
            throw "关联目录完整路径核验失败：$($check.Reason)"
        }
    }
    return $st
}

function Assert-TaskFolderAndPrompt {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Expected,
        [Parameter(Mandatory = $true)]$WinInfo,
        [bool]$IsFollowUp = $false
    )
    $appr = Find-ApprovalOrModal $WinInfo
    if ($appr) { throw '发送前检测到待审批或模态弹窗，已停止发送。' }
    $st = Read-GeminiWindowState $WinInfo
    if (-not $IsFollowUp -and $st.TaskToggleState -ne 'On') {
        throw '发送前任务模式已丢失，已停止发送。'
    }
    $leaf = Split-Path -Path (Normalize-FullPath $Path) -Leaf
    if ($st.FolderChipCount -ne 1 -or $st.FolderChipClass -ne 'folder-chip has-selection' -or $st.FolderChipName -ne $leaf) {
        throw "发送前关联文件夹芯片异常（Name=$($st.FolderChipName), Class=$($st.FolderChipClass)），已停止发送。"
    }
    if ($st.ExtraAttachments -gt 0) { throw '发送前检测到额外附件，已停止发送。' }
    $normActual = ($st.EditValueTrim -replace "`r`n", "`n").Trim()
    $normExpect = ($Expected -replace "`r`n", "`n").Trim()
    if ($normActual -ne $normExpect) {
        throw "提示词读回不匹配（实际长度=$($normActual.Length)，期望长度=$($normExpect.Length)），已停止发送。"
    }
    if ($st.SendButtonCount -ne 1 -or -not $st.SendButton) {
        throw "未定位到唯一可用的发送按钮（数量=$($st.SendButtonCount)），已停止发送。"
    }
    return $st
}

function Ensure-BlankTaskMode {
    param([Parameter(Mandatory = $true)]$WinInfo)
    $appr = Find-ApprovalOrModal $WinInfo
    if ($appr) { throw '存在待审批或模态弹窗，请先在 Gemini 客户端核实。' }

    $st = Read-GeminiWindowState $WinInfo
    if (-not $st.IsLoggedInUi) { throw '未识别中文版已登录主界面。' }
    if ($st.HasStop) { throw 'Gemini 当前正在生成回答，请等待完成后重试。' }
    if ($st.HasSend -or (-not $st.IsEditorBlank)) { throw '检测到未发送草稿，已保留草稿并停止操作。' }

    if ($st.HasCopyPrompt -or $st.EditValueTrim -eq '接着提问' -or -not $st.TaskButton) {
        if (-not $st.NewChatControl) { throw '无法定位「发起新对话」控件，无法切换到空白新对话。' }
        [void][GeminiWin32Bridge]::SetForegroundWindow($WinInfo.Hwnd)
        Start-Sleep -Milliseconds 300
        $st.NewChatControl.GetCurrentPattern($script:InvokePat).Invoke()
        for ($i = 0; $i -lt 10; $i++) {
            Start-Sleep -Milliseconds 400
            $st = Read-GeminiWindowState $WinInfo
            if (-not $st.HasCopyPrompt -and -not $st.HasSend -and $st.IsEditorBlank -and $st.TaskButton) { break }
        }
        if ($st.HasCopyPrompt -or $st.HasSend -or -not $st.IsEditorBlank) {
            throw '点击「发起新对话」后仍未进入空白新对话。'
        }
    }

    if (-not $st.TaskButton) { throw '未找到「任务」切换按钮。' }
    if ($st.TaskToggleState -ne 'On') {
        $st.TaskButton.GetCurrentPattern($script:TogglePat).Toggle()
        Start-Sleep -Milliseconds 1200
        $st = Read-GeminiWindowState $WinInfo
        if ($st.TaskToggleState -ne 'On' -or $st.EditValueTrim -notin @('描述任务', '')) {
            throw "未能确认进入任务模式（Toggle=$($st.TaskToggleState), Edit='$($st.EditValueTrim)'）。"
        }
    }
}

function Connect-TaskFolder {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [Parameter(Mandatory = $true)][string]$FullPath
    )
    $normPath = Normalize-FullPath $FullPath
    $leaf = Split-Path -Path $normPath -Leaf

    $st = Read-GeminiWindowState $WinInfo
    if ($st.FolderChipCount -ne 1 -or -not $st.FolderChip) {
        throw "未找到唯一 folder-chip 控件（数量=$($st.FolderChipCount)）。"
    }

    if ($st.FolderChipClass -eq 'folder-chip has-selection' -and $st.FolderChipName -eq $leaf) {
        $check = Test-SelectedFolderFullPath -WinInfo $WinInfo -ExpectedFullPath $normPath
        if ($check.Matched) { return }
    }

    [void][GeminiWin32Bridge]::SetForegroundWindow($WinInfo.Hwnd)
    Start-Sleep -Milliseconds 250

    $ep = $st.FolderChip.GetCurrentPattern($script:ExpandPat)
    $ep.Expand()
    Start-Sleep -Milliseconds 800

    $items2 = $WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    $targetDisplay = "$leaf $normPath"
    $matchedItems = @($items2 | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.ListItem' -and
        $_.Current.ClassName -match 'folder-menu-item' -and
        $_.Current.Name.Trim().ToLowerInvariant() -eq $targetDisplay.ToLowerInvariant()
    })
    if ($matchedItems.Count -eq 1) {
        $matchedItems[0].GetCurrentPattern($script:InvokePat).Invoke()
        Start-Sleep -Milliseconds 1000
        return
    }

    $addBtns = @($items2 | Where-Object {
        $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and
        $_.Current.ClassName -eq 'add-folder-item' -and
        $_.Current.Name -eq '添加新文件夹'
    })
    if ($addBtns.Count -ne 1) {
        try { $ep.Collapse() } catch {}
        throw "未找到唯一的「添加新文件夹」按钮（数量=$($addBtns.Count)）。"
    }
    $addBtns[0].GetCurrentPattern($script:InvokePat).Invoke()

    $dlg = $null
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep -Milliseconds 200
        $cws = $WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Children, $script:WinCond)
        $m = @($cws | Where-Object { $_.Current.ClassName -eq '#32770' -and $_.Current.Name -eq '选择文件夹' })
        if ($m.Count -eq 1) { $dlg = $m[0]; break }
    }
    if (-not $dlg) { throw '未等到系统「选择文件夹」对话框。' }
    $dlgHwnd = [IntPtr]$dlg.Current.NativeWindowHandle
    [void][GeminiWin32Bridge]::SetForegroundWindow($dlgHwnd)
    Start-Sleep -Milliseconds 300

    $direct = $dlg.FindAll([Windows.Automation.TreeScope]::Children, [Windows.Automation.Condition]::TrueCondition)
    $editCtrl = @($direct | Where-Object { $_.Current.AutomationId -eq '1152' -and $_.Current.ClassName -eq 'Edit' })[0]
    $okCtrl = @($direct | Where-Object { $_.Current.AutomationId -eq '1' -and $_.Current.ClassName -eq 'Button' -and $_.Current.Name -eq '选择文件夹' })[0]
    if (-not $editCtrl -or -not $okCtrl) {
        [void][GeminiWin32Bridge]::SendMessage($dlgHwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
        throw '系统「选择文件夹」对话框缺少 Edit(1152) 或 选择文件夹(1) 控件。'
    }
    $editHwnd = [IntPtr]$editCtrl.Current.NativeWindowHandle
    $okHwnd = [IntPtr]$okCtrl.Current.NativeWindowHandle

    [void][GeminiWin32Bridge]::SendMessage($editHwnd, 0x000C, [IntPtr]::Zero, $normPath)
    Start-Sleep -Milliseconds 200
    $rb = [GeminiWin32Bridge]::GetWindowTextRaw($editHwnd)
    if ($rb -ne $normPath) {
        [void][GeminiWin32Bridge]::SendMessage($dlgHwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
        throw "系统对话框路径读回不一致：$rb"
    }
    [void][GeminiWin32Bridge]::SendMessage($okHwnd, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 1200

    $rem = @($WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Children, $script:WinCond) | Where-Object { $_.Current.ClassName -eq '#32770' })
    if ($rem.Count -gt 0) {
        $subErr = $rem[0].FindAll([Windows.Automation.TreeScope]::Children, $script:WinCond)
        if ($subErr.Count -gt 0) {
            throw "系统文件夹对话框弹出错误子窗口：$($subErr[0].Current.Name)"
        }
        $rb2 = [GeminiWin32Bridge]::GetWindowTextRaw($editHwnd)
        $dAll = $rem[0].FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
        $addr = @($dAll | Where-Object { $_.Current.Name -like '地址:*' } | ForEach-Object { $_.Current.Name }) -join ' '
        if ($addr -like "*$normPath*" -or $rb2 -eq $leaf) {
            [void][GeminiWin32Bridge]::SendMessage($okHwnd, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 1200
        } else {
            [void][GeminiWin32Bridge]::SetForegroundWindow($dlgHwnd)
            [void][GeminiWin32Bridge]::SetFocus($editHwnd)
            Start-Sleep -Milliseconds 150
            Set-Clipboard -Value $normPath
            [System.Windows.Forms.SendKeys]::SendWait('^a^v')
            Start-Sleep -Milliseconds 300
            $rb3 = [GeminiWin32Bridge]::GetWindowTextRaw($editHwnd)
            if ($rb3 -ne $normPath) {
                [void][GeminiWin32Bridge]::SendMessage($dlgHwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
                throw "剪贴板补救后路径仍不匹配：$rb3"
            }
            [void][GeminiWin32Bridge]::SendMessage($okHwnd, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 1200
        }
        $rem2 = @($WinInfo.Element.FindAll([Windows.Automation.TreeScope]::Children, $script:WinCond) | Where-Object { $_.Current.ClassName -eq '#32770' })
        if ($rem2.Count -gt 0) {
            [void][GeminiWin32Bridge]::SendMessage($dlgHwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
            throw '系统文件夹选择对话框未能关闭，已安全取消。'
        }
    }
    Start-Sleep -Milliseconds 1000
}

function Set-EditorPromptText {
    param(
        [Parameter(Mandatory = $true)]$WinInfo,
        [Parameter(Mandatory = $true)][string]$TextToSet
    )
    $st = Read-GeminiWindowState $WinInfo
    $method = 'ValuePattern'
    $st.EditElement.GetCurrentPattern($script:ValuePat).SetValue($TextToSet)
    Start-Sleep -Milliseconds 600
    $st2 = Read-GeminiWindowState $WinInfo
    $normAct = ($st2.EditValueTrim -replace "`r`n", "`n").Trim()
    $normExp = ($TextToSet -replace "`r`n", "`n").Trim()
    if ($normAct -ne $normExp) {
        $method = 'ClipboardPaste'
        [void][GeminiWin32Bridge]::SetForegroundWindow($WinInfo.Hwnd)
        Start-Sleep -Milliseconds 200
        $st2.EditElement.SetFocus()
        Start-Sleep -Milliseconds 200
        Set-Clipboard -Value $TextToSet
        [System.Windows.Forms.SendKeys]::SendWait('^a^v')
        Start-Sleep -Milliseconds 600
    }
    return $method
}

function Test-DoneReceiptFile {
    param(
        [Parameter(Mandatory = $true)][string]$DonePath,
        [Parameter(Mandatory = $true)][string]$ExpectedTaskId,
        [Parameter(Mandatory = $true)][string]$Mode
    )
    if (-not (Test-Path -LiteralPath $DonePath)) {
        return [pscustomobject]@{ Status = 'missing'; Data = $null; Error = $null }
    }
    $attr = [System.IO.File]::GetAttributes($DonePath)
    if (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = '回执文件为符号链接或重解析点，已拒绝。' }
    }
    if (($attr -band [System.IO.FileAttributes]::Directory) -ne 0) {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = '回执路径是目录而非普通文件。' }
    }
    $item1 = Get-Item -LiteralPath $DonePath
    if ($item1.Length -lt 1) {
        return [pscustomobject]@{ Status = 'missing'; Data = $null; Error = $null }
    }

    if ($Mode -eq 'RawText') {
        if ($item1.Length -gt 256) {
            return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = "RawText 回执文件过大（$($item1.Length) 字节）。" }
        }
        Start-Sleep -Milliseconds 2000
        $item2 = Get-Item -LiteralPath $DonePath
        if ($item2.Length -ne $item1.Length) {
            return [pscustomobject]@{ Status = 'missing'; Data = $null; Error = $null }
        }
        return [pscustomobject]@{
            Status = 'done'
            Data   = [ordered]@{ mode = 'RawText'; size_bytes = $item2.Length }
            Error  = $null
        }
    }

    Start-Sleep -Milliseconds 1000
    $item2 = Get-Item -LiteralPath $DonePath
    if ($item2.Length -ne $item1.Length) {
        return [pscustomobject]@{ Status = 'missing'; Data = $null; Error = $null }
    }
    if ($item2.Length -gt 1048576) {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = 'JSON 回执文件超过 1MB 限制。' }
    }
    try {
        $rawText = Get-Content -LiteralPath $DonePath -Raw -Encoding UTF8
        $parsed = $rawText | ConvertFrom-Json
    } catch {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = "回执不是有效的 UTF-8 JSON：$($_.Exception.Message)" }
    }
    if ($null -eq $parsed -or $parsed.task_id -ne $ExpectedTaskId) {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = '回执缺少 task_id 或与当前任务不匹配。' }
    }
    if ($null -eq $parsed.ok -or $parsed.ok -isnot [bool]) {
        return [pscustomobject]@{ Status = 'invalid'; Data = $null; Error = '回执字段 ok 必须是 JSON 布尔值。' }
    }
    if (-not $parsed.ok) {
        return [pscustomobject]@{ Status = 'failed'; Data = $parsed; Error = '任务回执报告失败。' }
    }
    return [pscustomobject]@{ Status = 'done'; Data = $parsed; Error = $null }
}

function Wait-SingleRoundReceipt {
    param(
        [Parameter(Mandatory = $true)][string]$ExpectedTaskId,
        [Parameter(Mandatory = $true)][Diagnostics.Stopwatch]$Stopwatch,
        [int]$IntervalSec = 3,
        [int]$TimeoutSec = 600
    )
    while ($Stopwatch.Elapsed.TotalSeconds -lt $TimeoutSec) {
        $script:RoundResult = $null
        Invoke-WithStateLock {
            $task = Load-ActiveTask
            if (-not $task -or $task['task_id'] -ne $ExpectedTaskId) {
                throw "活跃任务不匹配当前监听 ID：$ExpectedTaskId"
            }
            $winInfo = Get-GeminiMainWindow
            $appr = Find-ApprovalOrModal $winInfo
            if ($appr) {
                $task['status'] = 'awaiting_approval'
                $task['pending_approval'] = $appr
                $task['updated_at'] = (Get-Date).ToString('o')
                Save-ActiveTask $task
                $script:RoundResult = [pscustomobject]@{
                    Kind = 'APPROVAL_NEEDED'
                    Task = $task
                    Data = $appr
                }
                return
            }

            if ($task['status'] -eq 'awaiting_approval') {
                $task['status'] = 'running'
                $task['pending_approval'] = $null
                $task['updated_at'] = (Get-Date).ToString('o')
                Save-ActiveTask $task
            }

            $chk = Test-DoneReceiptFile -DonePath $task['done_file'] -ExpectedTaskId $ExpectedTaskId -Mode $task['receipt_mode']
            if ($chk.Status -eq 'invalid') {
                $script:RoundResult = [pscustomobject]@{ Kind = 'INVALID_DONE'; Task = $task; Error = $chk.Error }
                return
            }
            if ($chk.Status -eq 'failed') {
                $script:RoundResult = [pscustomobject]@{ Kind = 'TASK_ERROR'; Task = $task; Data = $chk.Data }
                return
            }
            if ($chk.Status -eq 'done') {
                $script:RoundResult = [pscustomobject]@{ Kind = 'RECEIPT_OK'; Task = $task; Data = $chk.Data }
                return
            }
        }
        if ($null -ne $script:RoundResult) {
            return $script:RoundResult
        }
        Start-Sleep -Seconds $IntervalSec
    }
    return [pscustomobject]@{ Kind = 'TIMEOUT'; Task = $null; Data = $null }
}

function Send-FollowUpRework {
    param(
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Task,
        [Parameter(Mandatory = $true)][string]$NewTaskId,
        [Parameter(Mandatory = $true)][string]$NewMarkerPath,
        [Parameter(Mandatory = $true)][string]$ReworkPrompt
    )
    $winInfo = Get-GeminiMainWindow -RestoreIfMinimized
    $appr = Find-ApprovalOrModal $winInfo
    if ($appr) { throw '返工发送前检测到审批弹窗，停止。' }

    $idle = Wait-OrStopOwnTurn -WinInfo $winInfo -ExpectedCwd $Task['cwd'] -GraceSeconds 6
    if ($idle.Status -eq 'APPROVAL') { throw '返工发送前检测到审批弹窗，停止。' }
    if ($idle.Status -ne 'IDLE') { throw '上一轮仍在生成中，无法发起返工。' }
    $st = Read-GeminiWindowState $winInfo
    if ($st.HasSend -or (-not $st.IsEditorBlank)) { throw '返工发送前输入框非空，已保护草稿并停止。' }

    $inputMethod = Set-EditorPromptText -WinInfo $winInfo -TextToSet $ReworkPrompt
    $stReady = Assert-TaskFolderAndPrompt -Path $Task['cwd'] -Expected $ReworkPrompt -WinInfo $winInfo -IsFollowUp:$true

    $Task['task_id'] = $NewTaskId
    $Task['done_file'] = $NewMarkerPath
    $Task['status'] = 'sending'
    $Task['input_method'] = $inputMethod
    $Task['updated_at'] = (Get-Date).ToString('o')
    Save-ActiveTask $Task

    try {
        $stReady.SendButton.GetCurrentPattern($script:InvokePat).Invoke()
        Start-Sleep -Milliseconds 1500
        $stAfter = Read-GeminiWindowState $winInfo
        $hasNewId = [bool]($stAfter.Names -match [regex]::Escape($NewTaskId))
        if (-not ($stAfter.HasStop -or $hasNewId -or $stAfter.EditValueTrim -in @('接着提问', '描述任务', '接下来做什么', '接下来做什么？', '问问 Gemini', ''))) {
            throw '返工发送后无法确认输入框已清空。'
        }
        $Task['status'] = 'running'
        $Task['updated_at'] = (Get-Date).ToString('o')
        Save-ActiveTask $Task
    } catch {
        $Task['status'] = 'uncertain'
        $Task['updated_at'] = (Get-Date).ToString('o')
        Save-ActiveTask $Task
        throw "返工发送状态不明确：$($_.Exception.Message)"
    }
}

function Watch-And-VerifyLoop {
    param(
        [Parameter(Mandatory = $true)][string]$InitialTaskId,
        [int]$IntervalSec = 3,
        [int]$TimeoutSec = 600,
        $BeforeSnapshot = $null,
        $GateConfig = $null
    )
    if ($IntervalSec -le 0 -or $TimeoutSec -le 0) {
        throw 'IntervalSeconds 与 TimeoutSeconds 必须为正整数。'
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $currentTaskId = $InitialTaskId
    $baseTaskId = $InitialTaskId
    $retriesUsed = 0
    $maxRetriesAllowed = if ($GateConfig) { [int]$GateConfig['max_retries'] } else { 0 }

    while ($true) {
        $round = Wait-SingleRoundReceipt -ExpectedTaskId $currentTaskId -Stopwatch $sw -IntervalSec $IntervalSec -TimeoutSec $TimeoutSec

        if ($round.Kind -eq 'TIMEOUT') {
            Write-EventJson -Event 'TIMEOUT' -Data @{
                task_id      = $currentTaskId
                retries_used = $retriesUsed
                note         = '等待超时，任务占用仍保留，请核实 Gemini 客户端或继续运行 -Action watch，禁止自动重发。'
            } -ExitCode 124
        }
        if ($round.Kind -eq 'APPROVAL_NEEDED') {
            Write-EventJson -Event 'APPROVAL_NEEDED' -Data @{
                task_id   = $currentTaskId
                cwd       = $round.Task['cwd']
                done_file = $round.Task['done_file']
                approval  = $round.Data
                note      = '检测到审批或弹窗，已暂停监听。请本人在 Gemini 客户端核对处理后，再运行 -Action watch 恢复监听。'
            } -ExitCode 20
        }
        if ($round.Kind -eq 'INVALID_DONE') {
            Write-EventJson -Event 'INVALID_DONE' -Data @{
                task_id   = $currentTaskId
                done_file = $round.Task['done_file']
                error     = $round.Error
            } -ExitCode 1
        }
        if ($round.Kind -eq 'TASK_ERROR') {
            Invoke-WithStateLock { Clear-ActiveTaskFile }
            Write-EventJson -Event 'TASK_ERROR' -Data @{
                task_id   = $currentTaskId
                done_file = $round.Task['done_file']
                result    = $round.Data
            } -ExitCode 1
        }

        # RECEIPT_OK
        $task = $round.Task
        $receiptData = $round.Data

        # RawText 模式不做 JSON 质量门禁，不删除回执文件
        if ($task['receipt_mode'] -eq 'RawText') {
            Invoke-WithStateLock { Clear-ActiveTaskFile }
            Write-EventJson -Event 'DONE' -Data @{
                task_id         = $currentTaskId
                cwd             = $task['cwd']
                receipt_mode    = 'RawText'
                model           = $task['model']
                done_file       = $task['done_file']
                elapsed_seconds = [int]$sw.Elapsed.TotalSeconds
                result          = $receiptData
                cleanup_warning = $null
            } -ExitCode 0
        }

        # Json 模式：计算工作区 Diff 并运行本地零额度硬性质量门禁
        $diff = $null
        $gateReport = $null
        if ($null -ne $BeforeSnapshot) {
            $hintPaths = @()
            if ($GateConfig) {
                $hintPaths += @($GateConfig['expected_outputs'])
                $hintPaths += @($GateConfig['allowed_write_paths'])
                $hintPaths += @($GateConfig['read_only_paths'])
            }
            $afterSnap = Get-WorkspaceSnapshot -Root $task['cwd'] -TargetHintPaths $hintPaths
            $diff = Compare-WorkspaceSnapshot -Before $BeforeSnapshot -After $afterSnap

            if ($GateConfig) {
                $gateReport = Invoke-QualityGate `
                    -FullCwd $task['cwd'] `
                    -Diff $diff `
                    -ExpectedOutputs $GateConfig['expected_outputs'] `
                    -AllowedWritePaths $GateConfig['allowed_write_paths'] `
                    -ReadOnlyPaths $GateConfig['read_only_paths'] `
                    -CheckPlaceholders ([bool]$GateConfig['forbid_placeholders']) `
                    -MinBytes ([int]$GateConfig['min_output_bytes']) `
                    -VerifyCmd ([string]$GateConfig['verify_command'])
            }
        }

        # 门禁未通过时的靶向自动返工逻辑
        if ($gateReport -and (-not $gateReport['passed'])) {
            $idleBeforeRework = Wait-OrStopOwnTurn -WinInfo (Get-GeminiMainWindow) -ExpectedCwd $task['cwd'] -GraceSeconds 10
            if ($idleBeforeRework.Status -eq 'APPROVAL') {
                Write-EventJson -Event 'APPROVAL_NEEDED' -Data @{
                    task_id   = $currentTaskId
                    cwd       = $task['cwd']
                    done_file = $task['done_file']
                    approval  = $idleBeforeRework.Approval
                    note      = '质检后等待收尾期间检测到审批弹窗，已暂停。'
                } -ExitCode 20
            }
            # 清理本轮已消费的回执文件
            try {
                if (Test-Path -LiteralPath $task['done_file']) { Remove-Item -LiteralPath $task['done_file'] -Force }
            } catch {}

            if ($retriesUsed -lt $maxRetriesAllowed) {
                $retriesUsed++
                $newTaskId = "$baseTaskId-r$retriesUsed"
                $newMarker = Resolve-SafeDoneFilePath -FullCwd $task['cwd'] -RawDoneFile ".gemini-task-done-$newTaskId.json"
                $reworkPrompt = Build-ReworkPrompt `
                    -BaseTaskId $baseTaskId `
                    -RetryTaskId $newTaskId `
                    -NewMarkerPath $newMarker `
                    -Failures $gateReport['failures'] `
                    -AllowedWritePaths $GateConfig['allowed_write_paths'] `
                    -ReadOnlyPaths $GateConfig['read_only_paths']

                Invoke-WithStateLock {
                    $freshTask = Load-ActiveTask
                    $freshTask['retries_used'] = $retriesUsed
                    Send-FollowUpRework -Task $freshTask -NewTaskId $newTaskId -NewMarkerPath $newMarker -ReworkPrompt $reworkPrompt
                }
                $currentTaskId = $newTaskId
                continue
            }

            # 达到返工上限，清理活跃锁并交回 Antigravity 接管修复
            Invoke-WithStateLock { Clear-ActiveTaskFile }
            $gateOut = [ordered]@{
                passed       = $false
                retries_used = $retriesUsed
                failures     = $gateReport['failures']
                checks       = $gateReport['checks']
            }
            Write-EventJson -Event 'QUALITY_GATE_FAILED' -Data @{
                task_id         = $currentTaskId
                base_task_id    = $baseTaskId
                cwd             = $task['cwd']
                model           = $task['model']
                elapsed_seconds = [int]$sw.Elapsed.TotalSeconds
                changed_files   = $diff
                quality_gate    = $gateOut
                gemini_result   = $receiptData
                note            = '已达到自动返工上限，本地质量门禁仍未通过，请由 Antigravity 接管修复。'
            } -ExitCode 21
        }

        # 全部通过：先等待前端聊天气泡自然收尾（最多 10 秒，超时仅对本任务安全结束收尾），再清理隐藏回执文件与活跃锁
        [void](Wait-OrStopOwnTurn -WinInfo (Get-GeminiMainWindow) -ExpectedCwd $task['cwd'] -GraceSeconds 10)
        $cleanupWarn = $null
        if (-not [bool]$task['keep_done_file']) {
            try {
                if (Test-Path -LiteralPath $task['done_file']) { Remove-Item -LiteralPath $task['done_file'] -Force }
            } catch {
                $cleanupWarn = "回执校验已通过，但自动清理隐藏回执文件失败：$($_.Exception.Message)"
            }
        }
        Invoke-WithStateLock { Clear-ActiveTaskFile }

        $finalGate = if ($gateReport) {
            [ordered]@{
                passed       = $true
                retries_used = $retriesUsed
                checks       = $gateReport['checks']
            }
        } else { $null }

        Write-EventJson -Event 'DONE' -Data @{
            task_id         = $currentTaskId
            base_task_id    = $baseTaskId
            cwd             = $task['cwd']
            receipt_mode    = 'Json'
            model           = $task['model']
            done_file       = $task['done_file']
            elapsed_seconds = [int]$sw.Elapsed.TotalSeconds
            changed_files   = $diff
            quality_gate    = $finalGate
            result          = $receiptData
            cleanup_warning = $cleanupWarn
        } -ExitCode 0
    }
}

# ==================== 主入口 ====================
try {
    switch ($Action) {
        'status' {
            Invoke-WithStateLock { $script:TmpActive = Load-ActiveTask }
            Write-EventJson -Event 'STATUS' -Data @{ active_task = $script:TmpActive } -ExitCode 0
        }

        'clear' {
            Invoke-WithStateLock {
                $task = Load-ActiveTask
                if (-not $task) {
                    $script:TmpClear = @{ Code = 0; Event = 'CLEAR'; Data = @{ cleared = $false } }
                    return
                }
                $curId = $task['task_id']
                if ($TaskId -and $TaskId -ne $curId) {
                    $script:TmpClear = @{ Code = 1; Event = 'ERROR'; Data = @{ task_id = $curId; error = '任务 ID 不匹配，未清理。' } }
                    return
                }
                if (-not $TaskId -and -not $Force) {
                    $script:TmpClear = @{ Code = 1; Event = 'ERROR'; Data = @{ task_id = $curId; error = '请先确认客户端任务已结束，再提供匹配的 -TaskId 或显式使用 -Force。' } }
                    return
                }
                Clear-ActiveTaskFile
                $script:TmpClear = @{ Code = 0; Event = 'CLEAR'; Data = @{ cleared = $true; task_id = $curId } }
            }
            Write-EventJson -Event $script:TmpClear.Event -Data $script:TmpClear.Data -ExitCode $script:TmpClear.Code
        }

        'check' {
            $winInfo = Get-GeminiMainWindow -RestoreIfMinimized
            $appr = Find-ApprovalOrModal $winInfo
            $st = Read-GeminiWindowState $winInfo
            $fullFolderCheck = $null
            if ($Cwd) {
                $normCwd = Assert-PlainDirectory $Cwd
                $fullFolderCheck = Test-SelectedFolderFullPath -WinInfo $winInfo -ExpectedFullPath $normCwd
            }
            Write-EventJson -Event 'CHECK_OK' -Data @{
                pid               = $winInfo.Pid
                has_google_acct   = $st.HasGoogleAccount
                has_new_chat      = $st.HasNewChat
                model             = $st.Model
                task_toggle       = $st.TaskToggleState
                is_editor_blank   = $st.IsEditorBlank
                has_send          = $st.HasSend
                has_stop          = $st.HasStop
                has_copy_prompt   = $st.HasCopyPrompt
                folder_chip_name  = $st.FolderChipName
                folder_chip_class = $st.FolderChipClass
                extra_attachments = $st.ExtraAttachments
                approval          = $appr
                folder_check      = $fullFolderCheck
            } -ExitCode 0
        }

        'selftest-gate' {
            if ([string]::IsNullOrWhiteSpace($Cwd)) { throw 'selftest-gate 需要提供 -Cwd。' }
            $fullCwd = Assert-PlainDirectory $Cwd
            $cfg = Merge-SpecOptions -BoundParams $PSBoundParameters
            # 将目录中全部现有文件视作 modified/created 用于离线门禁测试，或由 SpecFile/参数直接检查
            $snap = Get-WorkspaceSnapshot -Root $fullCwd
            $allRels = @($snap['files'].Values | ForEach-Object { $_['rel'] })
            $simDiff = [ordered]@{ created = @(); modified = $allRels; deleted = @(); snapshot_truncated = $snap['truncated'] }
            $report = Invoke-QualityGate `
                -FullCwd $fullCwd `
                -Diff $simDiff `
                -ExpectedOutputs $cfg['expected_outputs'] `
                -AllowedWritePaths $cfg['allowed_write_paths'] `
                -ReadOnlyPaths $cfg['read_only_paths'] `
                -CheckPlaceholders ([bool]$cfg['forbid_placeholders']) `
                -MinBytes ([int]$cfg['min_output_bytes']) `
                -VerifyCmd ([string]$cfg['verify_command'])
            $code = if ($report['passed']) { 0 } else { 21 }
            Write-EventJson -Event 'SELFTEST_GATE' -Data @{ cwd = $fullCwd; quality_gate = $report } -ExitCode $code
        }

        'watch' {
            Invoke-WithStateLock {
                $task = Load-ActiveTask
                if (-not $task) { throw '当前没有活跃任务。' }
                if ($TaskId -and $TaskId -ne $task['task_id']) {
                    throw "监听 ID 不匹配。当前活跃任务 ID：$($task['task_id'])"
                }
                $script:TmpWatchId = $task['task_id']
            }
            Watch-And-VerifyLoop -InitialTaskId $script:TmpWatchId -IntervalSec $IntervalSeconds -TimeoutSec $TimeoutSeconds
        }

        { $_ -in @('run', 'dispatch') } {
            $cfg = Merge-SpecOptions -BoundParams $PSBoundParameters
            if ([string]::IsNullOrWhiteSpace($Cwd) -or [string]::IsNullOrWhiteSpace($cfg['prompt'])) {
                throw 'run / dispatch 必须提供有效的 -Cwd 与非空 -Prompt（或通过 -SpecFile 提供 prompt）。'
            }
            $fullCwd = Assert-PlainDirectory $Cwd
            $effectiveMode = $cfg['receipt_mode']

            if ($effectiveMode -eq 'RawText') {
                if ([string]::IsNullOrWhiteSpace($cfg['task_id']) -or [string]::IsNullOrWhiteSpace($cfg['done_file'])) {
                    throw 'RawText 模式必须显式指定 -TaskId 与 -DoneFile。'
                }
                $effectiveTaskId = $cfg['task_id'].Trim()
                $markerPath = Resolve-SafeDoneFilePath -FullCwd $fullCwd -RawDoneFile $cfg['done_file']
                $fullPrompt = $cfg['prompt'].Trim()
            } else {
                $effectiveTaskId = if ([string]::IsNullOrWhiteSpace($cfg['task_id'])) {
                    'task-' + ([guid]::NewGuid().ToString('N').Substring(0, 16))
                } else {
                    $cfg['task_id'].Trim()
                }
                $rawDone = if ([string]::IsNullOrWhiteSpace($cfg['done_file'])) {
                    ".gemini-task-done-$effectiveTaskId.json"
                } else {
                    $cfg['done_file']
                }
                $markerPath = Resolve-SafeDoneFilePath -FullCwd $fullCwd -RawDoneFile $rawDone
                $fullPrompt = Build-ContractPrompt -FullCwd $fullCwd -TaskIdVal $effectiveTaskId -MarkerPath $markerPath -Cfg $cfg
            }

            $beforeSnapshot = $null
            if ($effectiveMode -eq 'Json') {
                $hints = @()
                $hints += @($cfg['expected_outputs'])
                $hints += @($cfg['allowed_write_paths'])
                $hints += @($cfg['read_only_paths'])
                $beforeSnapshot = Get-WorkspaceSnapshot -Root $fullCwd -TargetHintPaths $hints
            }

            Invoke-WithStateLock {
                $occupied = Load-ActiveTask
                if ($occupied) {
                    $script:TmpDispatch = @{
                        Code  = 1
                        Event = 'BUSY'
                        Data  = @{ task_id = $occupied['task_id']; status = $occupied['status']; note = '已有活跃任务占用，禁止并发派发。' }
                    }
                    return
                }
                if (Test-Path -LiteralPath $markerPath) {
                    throw "目标回执文件已存在，请更换路径或先清理：$markerPath"
                }

                $winInfo = Get-GeminiMainWindow -RestoreIfMinimized
                Ensure-BlankTaskMode -WinInfo $winInfo
                Ensure-GeminiModel -WinInfo $winInfo -TargetModel $cfg['model'] -AllowAutoSwitch ([bool]$cfg['auto_select_model'])

                if (-not $RequirePreAttached) {
                    Connect-TaskFolder -WinInfo $winInfo -FullPath $fullCwd
                }

                $apprAfterConnect = Find-ApprovalOrModal $winInfo
                if ($apprAfterConnect) {
                    $script:TmpDispatch = @{
                        Code  = 20
                        Event = 'APPROVAL_NEEDED'
                        Data  = @{ task_id = $effectiveTaskId; cwd = $fullCwd; approval = $apprAfterConnect; note = '关联目录后出现审批弹窗，尚未发送任务，请本人核对。' }
                    }
                    return
                }

                $stBefore = Assert-TaskFolderAndBlankDraft -Path $fullCwd -WinInfo $winInfo -VerifyFullPath:$true
                if ($cfg['model'] -and (-not (Test-ModelMatches -Actual $stBefore.Model -Expected $cfg['model']))) {
                    throw "指定模型为「$($cfg['model'])」，当前客户端为「$($stBefore.Model)」，已停止发送。"
                }

                $inputMethod = Set-EditorPromptText -WinInfo $winInfo -TextToSet $fullPrompt
                $stReady = Assert-TaskFolderAndPrompt -Path $fullCwd -Expected $fullPrompt -WinInfo $winInfo
                if ($cfg['model'] -and (-not (Test-ModelMatches -Actual $stReady.Model -Expected $cfg['model']))) {
                    throw '输入前后模型发生变化，已停止发送。'
                }

                $taskObj = [ordered]@{
                    task_id        = $effectiveTaskId
                    base_task_id   = $effectiveTaskId
                    pid            = $winInfo.Pid
                    hwnd           = [int64]$winInfo.Hwnd
                    status         = 'sending'
                    cwd            = $fullCwd
                    done_file      = $markerPath
                    receipt_mode   = $effectiveMode
                    keep_done_file = [bool]$cfg['keep_done_file']
                    model          = $stReady.Model
                    input_method   = $inputMethod
                    retries_used   = 0
                    created_at     = (Get-Date).ToString('o')
                    updated_at     = (Get-Date).ToString('o')
                }
                Save-ActiveTask $taskObj

                try {
                    $stReady.SendButton.GetCurrentPattern($script:InvokePat).Invoke()
                    Start-Sleep -Milliseconds 1500
                    $stAfter = Read-GeminiWindowState $winInfo
                    $hasTaskInView = [bool]($stAfter.Names -match [regex]::Escape($effectiveTaskId))
                    if (-not ($stAfter.HasStop -or $hasTaskInView -or $stAfter.EditValueTrim -in @('接着提问', '描述任务', '接下来做什么', '接下来做什么？', '问问 Gemini', ''))) {
                        throw '发送后无法确认输入框已清空或任务已启动。'
                    }
                    $taskObj['status'] = 'running'
                    $taskObj['updated_at'] = (Get-Date).ToString('o')
                    Save-ActiveTask $taskObj
                    $script:TmpDispatch = @{ Code = 0; Event = 'DISPATCHED'; Data = $taskObj }
                } catch {
                    $taskObj['status'] = 'uncertain'
                    $taskObj['updated_at'] = (Get-Date).ToString('o')
                    Save-ActiveTask $taskObj
                    $script:TmpDispatch = @{
                        Code  = 1
                        Event = 'SEND_UNCERTAIN'
                        Data  = @{
                            task_id = $effectiveTaskId
                            cwd     = $fullCwd
                            error   = "$($_.Exception.Message) 请先在 Gemini 核实是否已发送；活跃占用已保留，禁止自动重发。"
                        }
                    }
                }
            }

            $dispatchResult = $script:TmpDispatch
            if ($dispatchResult.Code -ne 0 -or $Action -eq 'dispatch') {
                Write-EventJson -Event $dispatchResult.Event -Data $dispatchResult.Data -ExitCode $dispatchResult.Code
            }
            Watch-And-VerifyLoop `
                -InitialTaskId $effectiveTaskId `
                -IntervalSec $IntervalSeconds `
                -TimeoutSec $TimeoutSeconds `
                -BeforeSnapshot $beforeSnapshot `
                -GateConfig $cfg
        }
    }
} catch {
    Write-EventJson -Event 'ERROR' -Data @{ error = $_.Exception.Message; line = $_.InvocationInfo.ScriptLineNumber } -ExitCode 1
}
