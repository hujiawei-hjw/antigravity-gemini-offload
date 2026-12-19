---
name: gemini-desktop-offload
description: >-
  将项目中简单、机械、独立、可自动验证的基础子任务安全分流给本机官方 Gemini 桌面客户端（任务模式）执行，
  以节省 Antigravity 额度，同时通过 Neon 模型锁定、结构化工单、工作区白名单防越界、本地零额度质量门禁
  （语法/占位符/单元测试）与最多 1 次同会话靶向自动返工确保输出质量不滑坡。
  触发词：省额度、外包给 Gemini 客户端、交给本地 Gemini 做、批量样板代码、批量数据清洗、资料初提取。
---

# Gemini 桌面端高质量协同派活指南（gemini-desktop-offload）

本技能通过同目录脚本 [Invoke-GeminiTask.ps1](./scripts/Invoke-GeminiTask.ps1) 调度 Windows 本机官方中文 Gemini 桌面客户端，实现「省 Antigravity 额度 + 零降质交付」。

## 执行前提与授权检查

1. **分诊确认**：确认该子任务属于规则 `gemini-desktop-offload.md` 中的 🟢 优先外包或 🟡 先定骨架再外包，且改动量足够值得外包（通常 > 30 行或涉及大文本/批量处理）。
2. **最小必要子目录**：只关联任务所需的最小本地子目录，严禁关联个人主目录或含凭据/密钥目录。
3. **首次接入确认**：若当前项目/子目录在本次会话中尚未获用户同意接入 Gemini 客户端，先向用户说明精确子目录路径与拟外包范围，获准后再执行；同一项目会话内已获准的目录后续简单任务自动外包。
4. **窗口体检**（可选快速确认）：
   ```powershell
   powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action check
   ```

## 标准派活流程（5 步保质）

### 第 1 步：编写高信噪比 JSON 工单（`-SpecFile`）
将工单 JSON 写入**被授权工作目录之外**的临时位置（例如 `$env:TEMP\gemini-spec-<id>.json`），避免污染项目目录。

工单关键字段（详见 [prompt-templates.md](./references/prompt-templates.md)）：
- `prompt`：清晰、单一、无歧义的核心目标
- `model`：固定 `"Neon"`，`auto_select_model`: `true`（防误用轻量 `4 Hydrogen`）
- `context_files`：必读参考文件（样式样本、接口定义、数据结构示例），杜绝盲写
- `expected_outputs`：必须产出的相对文件路径清单
- `allowed_write_paths`：允许创建/修改的白名单（防误改项目其他文件）
- `read_only_paths`：绝对禁止改动的关键文件
- `forbid_placeholders`：`true`（拦截 `TODO`/`FIXME`/`待补充`/`此处省略` 等敷衍半成品）
- `verify_command`：本地零额度硬性验收命令（如 `py -3 -m pytest tests/test_x.py -q` 或自定义校验脚本）
- `max_retries`：`1`（本地门禁失败时，允许脚本在当前 Gemini 会话自动发起最多 1 次靶向返工）

### 第 2 步：调用脚本执行并监听
```powershell
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" `
  -Action run `
  -Cwd "<最小必要子目录完整路径>" `
  -SpecFile "<工单JSON完整路径>" `
  -TimeoutSeconds 300
```
> 严禁添加 `-ExecutionPolicy Bypass`；脚本已保存为 UTF-8 with BOM，在 Windows PowerShell 5.1 下可直接运行。

### 第 3 步：按退出码处理结果
- **`0`（`DONE`）**：回执校验与本地质量门禁全部通过，隐藏回执与互斥锁已自动清理 → 进入第 4 步轻量抽检。
- **`20`（`APPROVAL_NEEDED`）**：Gemini 弹出权限/审批弹窗 → **立即暂停**，向用户完整展示脱敏弹窗内容与涉及路径，等用户本人处理后再用 `-Action watch -TaskId <id>` 恢复监听，绝不自动点同意。
- **`21`（`QUALITY_GATE_FAILED`）**：已用完自动返工次数仍未过门禁 → 检查返回的 `quality_gate.failures` 与 `changed_files`，**立刻由 Antigravity 亲自接管修复**（绝不盲目循环重试）。
- **`124`（`TIMEOUT`）**：等待超时，活跃锁保留 → 用 `-Action status` / 核实客户端原任务或继续 `-Action watch`，**禁止重复派发**。
- **`1`（`BUSY` / `SEND_UNCERTAIN` / `ERROR`）**：先 `-Action status` 核实客户端是否已有任务在跑，确认结束后再决定 `-Action clear -TaskId <id>` 或改由 Antigravity 亲自完成。

### 第 4 步：Antigravity 轻量抽检清单（Spot-Check）
拿到 `DONE` 后，Antigravity 用极少 token 完成以下 3 项快速核对，再向用户交付：
1. 检查 JSON 输出中的 `changed_files`：确认仅改动了预期文件，无意外增删。
2. 检查 `quality_gate.checks` 与 `retries_used`：确认语法检查、占位符检查与 `verify_command` 全部通过。
3. 快速抽读关键产出文件（或 `git diff`）的边界条件、命名风格与逻辑正确性，必要时顺手微调润色。

### 第 5 步：复盘沉淀
如果某类任务连续两次出现低质返工，说明该任务耦合度过高，应将其移出外包清单，直接由 Antigravity 处理。
