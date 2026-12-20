# 常见问题排查（Troubleshooting）

## 1. 提示系统版本不满足要求
- 官方 Gemini Windows 客户端的「任务模式本机文件夹关联」要求 **Windows 11 24H2 及以上**（`Build >= 26100`，客户端版 `ProductType = 1`）。
- 只读核对命令：
  ```powershell
  Get-CimInstance Win32_OperatingSystem | Select-Object Caption, BuildNumber, ProductType
  ```
- 不支持在 WSL、容器或旧版 Windows 11 23H2 上替代运行。

## 2. 中文控件识别失败或乱码
- **脚本编码**：Windows PowerShell 5.1 解析含中文字符串的 `.ps1` 文件时，若缺少 UTF-8 BOM 会按系统 ANSI/GBK 解码导致中文按钮名乱码。请确保 `Invoke-GeminiTask.ps1`、`install.ps1`、`uninstall.ps1` 均保留 **UTF-8 with BOM（`EF BB BF`）** 编码。
- **客户端语言**：当前脚本面向**官方中文版 Gemini 桌面客户端（v1.29.2+）**。若界面为英文或其他语言，需先在客户端切换为中文或按实际控件名称适配。

## 3. 最小化窗口或后台唤醒问题
- 脚本在 `check` / `run` / `dispatch` 时会自动恢复最小化窗口并等待 Chromium 无障碍控件树刷新。若仍提示找不到主窗口，请手动打开官方 Gemini 客户端，确认已登录且桌面上**只保留一个主窗口**。

## 4. 遇到退出码 `20`（`APPROVAL_NEEDED`）
- 这是安全机制生效：Gemini 弹出了目录授权、命令执行或其他审批弹窗。
- 本工具**绝不自动点击**任何同意或「始终允许」按钮。请您在 Gemini 窗口亲自核对请求内容与目录路径后手动处理，再执行：
  ```powershell
  powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action watch -TaskId "<本次task_id>"
  ```

## 5. 遇到退出码 `21`（`QUALITY_GATE_FAILED`）
- 说明 Gemini 完成了回执，但本地质量门禁在用完自动返工次数（默认 1 次）后仍有校验项未通过。
- 查看输出 JSON 中的 `quality_gate.failures` 与 `changed_files`：
  - 若由 Antigravity 调度，Antigravity 会直接接管修复；
  - 若存在越界改动，可通过 `git status` / `git diff` 快速核查。

## 6. 提示 `BUSY` 或需要清理残留活跃任务锁
- 本工具通过命名 Mutex 与 `%LOCALAPPDATA%\gemini-task-runner\active_task.json` 保证单任务互斥，防止并发错乱或重复发送。
- 先查看当前占用：
  ```powershell
  powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action status
  ```
- **确认 Gemini 客户端里原任务确实已经结束后**，再按匹配的 `-TaskId` 清理占用：
  ```powershell
  powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action clear -TaskId "<task_id>"
  ```

## 7. 客户端模型被切到了轻量档位 `4 Hydrogen`
- 日常 `Json` 模式默认锁定高质档位 **`Neon`**（兼容 `Neon` / `Neon 高`）并开启自动切换。
- 如确需放开模型限制，可在命令行显式传 `-Model "*"`（或在 `spec.json` 中设置 `"model": "*"`）。

## 8. 安装后 Antigravity 新对话没有自动触发分流
- **必须新开对话**：安装或更新全局规则后，已打开的旧对话不会重新加载新规则，请务必开启一个**全新对话**。
- **核对规则头部**：检查 `%USERPROFILE%\.gemini\config\rules\gemini-desktop-offload.md` 文件最开头是否包含 `trigger: always_on` 的 YAML frontmatter（缺少该头部时 Antigravity 不会将其作为常驻全局规则注入）。
- **检查客户端状态**：确认本机官方中文版 Gemini 桌面客户端已打开并已登录；可运行 `-Action check` 快速确认。

