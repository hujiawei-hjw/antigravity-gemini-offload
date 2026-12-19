# antigravity-gemini-offload

> **在 Windows 11 上让 Antigravity 把简单基础任务安全分流给本机官方 Gemini 桌面客户端执行——真省 Antigravity 额度，且通过本地质量门禁与自动返工守住质量底线。**

[![Platform](https://img.shields.io/badge/Platform-Windows%2011%2024H2%2B-0078D6)](#环境要求)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20Native-5391FE)](#环境要求)
[![License](https://img.shields.io/badge/License-MIT-green)](./LICENSE)

---

## 为什么做这个工具？

在真实项目开发中使用 **Antigravity** 时，大量额度往往消耗在**样板代码生成、批量数据清洗、格式转换、注释补全、资料要点初提取**等机械性基础工作上。而 Windows 本机的**官方 Gemini 桌面客户端（任务模式）**可以直接读写本地文件夹且不消耗 Antigravity 额度。

但直接「裸派活」往往会导致产出质量低、漏写字段、留下一堆 `TODO` 甚至误改无关文件。本项目提供了一套**全项目自动生效的协同体系**（Antigravity 全局路由规则 + 全局技能 + PowerShell UI Automation v2.0 质量门禁引擎）：

```mermaid
flowchart LR
    A["Antigravity 识别基础子任务"] --> B["编写结构化 JSON 工单 + 锁定 Neon 模型"]
    B --> C["Invoke-GeminiTask.ps1 精确关联唯一子目录"]
    C --> D["本机 Gemini 桌面客户端直接读写执行"]
    D --> E["本地零额度 4 重质量门禁校验"]
    E -- "未通过（<= 1 次）" --> F["同会话靶向自动返工"]
    F --> D
    E -- "全部通过" --> G["Antigravity 轻量抽检后交付"]
    E -- "仍未通过" --> H["返回差异与错误报告，Antigravity 接管修复"]
```

---

## 核心特性

1. **三区任务分诊（防乱派活）**：
   - 🟢 **优先外包**：样板代码（CRUD / dataclass / schema / mock 数据）、批量格式清洗与转换（CSV/JSON/MD）、独立小脚本、资料要点初提取与模板填充。
   - 🟡 **先定骨架再外包**：Antigravity 先定义接口签名、参考样本与测试用例，再交给 Gemini 填实现并过测试。
   - 🔴 **严禁外包**：系统架构设计、强耦合重构、疑难 Bug 根因排查、核心算法/论文创新论点、< 30 行微改动、含密钥与隐私数据的目录。
2. **默认锁定高质模型 `Neon`**：日常 `Json` 模式默认要求 `Neon`（自动兼容 `Neon` / `Neon 高`），检测到轻量档位 `4 Hydrogen` 时自动切回或拒绝派发。
3. **高精度结构化工单（`-SpecFile`）**：一次传入核心目标、必读参考文件、预期产物清单、允许写入白名单、只读保护文件、约束与验收标准，告别粗糙提示词与命令行转义问题。
4. **本地零额度 4 重硬性质量门禁**：
   - **Scope Guard（防越界）**：派发前后自动比对工作区文件哈希快照，拦截任何修改只读文件或白名单外文件的行为；
   - **产物与占位符校验**：验证所有预期输出存在、非空、非符号链接，自动拦截 `TODO` / `FIXME` / `NotImplementedError` / `待补充` / `此处省略` 等敷衍半成品；
   - **内置语法检查**：自动校验 `.json`（UTF-8 解析）、`.py`（`py_compile`）、`.ps1`（PowerShell Parser）；
   - **自定义验收命令（`-VerifyCommand`）**：支持在工作目录运行 `pytest`、`unittest` 或自定义校验脚本。
5. **同会话靶向自动返工（最多 1 次）+ 安全收尾**：本地门禁未通过时，脚本安全结束上一轮冗长收尾后直接在**同一 Gemini 会话**发回精准报错清单自动修复（不消耗 Antigravity 额度）；仍不通过则返回退出码 `21` 交由 Antigravity 接管。
6. **严密安全边界**：完整路径展开复核、单任务跨进程 Mutex 互斥锁、保留用户未发送草稿、全窗口实时审批弹窗拦截（**绝不自动点击任何同意或「始终允许」按钮**）。

---

## 环境要求

- **操作系统**：Windows 11 24H2 及以上（`Build >= 26100`，家庭版/专业版等桌面客户端版）
- **客户端**：官方中文版 [Gemini Windows 桌面客户端](https://gemini.google/desktop/)（已实测 `v1.29.2`，已登录且支持「任务」模式本机文件夹关联）
- **运行环境**：Windows PowerShell 5.1（系统自带，无需修改执行策略）；可选 Python 3.9+（用于 `.py` 语法检查与运行示例）

---

## 一键安装与卸载

### 安装（全项目自动生效）
```powershell
git clone https://github.com/hujiawei-hjw/antigravity-gemini-offload.git
cd antigravity-gemini-offload
powershell.exe -NoProfile -File .\install.ps1
```
安装脚本会将以下文件部署到 `%USERPROFILE%\.gemini\config\`（**不会**修改你已有的其他规则、技能或 `skills.json`）：
- `rules\gemini-desktop-offload.md`（全局路由规则）
- `skills\gemini-desktop-offload\`（全局技能、v2.0 派活引擎脚本与 4 套实战工单模板）

安装完成后，在 **Antigravity 中开启新对话**即可自动生效。

### 卸载
```powershell
powershell.exe -NoProfile -File .\uninstall.ps1
# 如需同时清理 %LOCALAPPDATA%\gemini-task-runner 状态目录，追加 -RemoveState
```

---

## 快速上手

### 1. 在 Antigravity 中日常使用
安装后，当你在一个新项目里推进开发时：
- Antigravity 遇到适合省额度的基础批量任务，会在**首次接入该项目最小必要子目录前**向你确认目录路径；
- 你同意后，同一项目会话内后续简单任务会自动走「`Neon` + 结构化工单 + 本地门禁 + 最多 1 次自动返工 + Antigravity 抽检」流程；
- 你也可以随时直接对 Antigravity 说：
  > 这部分基础数据清洗 / 样板代码交给本地 Gemini 客户端做。

### 2. 跑通内置演示示例（推荐先试！）
先把示例复制到任意临时本地目录再运行，体验完整质量门禁与自动返工：

**演示 1：高精度工单 + 只读保护 + Python/JSON/单元测试门禁**
```powershell
$demo1 = Join-Path $env:TEMP 'ago-demo-csv'
Copy-Item -Recurse -Force .\examples\csv-stats $demo1
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" `
  -Action run -Cwd $demo1 -SpecFile (Join-Path $demo1 'spec.json') -TimeoutSeconds 180
```

**演示 2：质量门禁拦截 → 同会话靶向自动返工 → 复检通过**
```powershell
$demo2 = Join-Path $env:TEMP 'ago-demo-rework'
Copy-Item -Recurse -Force .\examples\rework-demo $demo2
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" `
  -Action run -Cwd $demo2 -SpecFile (Join-Path $demo2 'spec.json') -TimeoutSeconds 240
```
该示例故意在初始工单中省略 `schema_version` 字段：首轮完成后 `verify_rework.py` 会精准拦截并触发脚本在同会话自动返工，最终返回 `DONE` 且 `retries_used: 1`。

---

## 常用子命令与退出码

```powershell
# 只读体检 Gemini 窗口与模型档位
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action check

# 查看活跃任务占用
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action status

# 仅派发 / 后续恢复监听 / 核实后清锁
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action dispatch -Cwd "<目录>" -SpecFile "<工单>"
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action watch -TaskId "<task_id>"
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action clear -TaskId "<task_id>"

# 离线测试质量门禁（不操作 Gemini 窗口）
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" -Action selftest-gate -Cwd "<目录>" -SpecFile "<工单>"
```

| 退出码 | 事件名 | 含义与处理方式 |
| --- | --- | --- |
| `0` | `DONE` / `DISPATCHED` / `CHECK_OK` / `STATUS` / `CLEAR` | 执行成功，门禁通过（`run` 模式下锁与隐藏回执已自动清理） |
| `20` | `APPROVAL_NEEDED` | 检测到客户端权限/审批弹窗，已暂停等待本人处理，处理后用 `-Action watch` 恢复 |
| `21` | `QUALITY_GATE_FAILED` | 已达自动返工上限仍未过质量门禁，交由 Antigravity 亲自接管修复 |
| `124` | `TIMEOUT` | 等待超时，保留活跃占用供核查与续听，禁止自动重发 |
| `1` | `BUSY` / `SEND_UNCERTAIN` / `INVALID_DONE` / `TASK_ERROR` / `ERROR` | 存在并发占用、发送状态不明或参数/执行异常，先运行 `-Action status` 核查 |

---

## 目录结构

```text
antigravity-gemini-offload/
├── install.ps1                                  # 一键安装到 ~/.gemini/config
├── uninstall.ps1                                # 一键卸载
├── rules/
│   └── gemini-desktop-offload.md                # 全局路由规则（三区任务分诊 + 质量铁律）
├── skills/
│   └── gemini-desktop-offload/
│       ├── SKILL.md                             # Antigravity 全局技能 SOP
│       ├── scripts/Invoke-GeminiTask.ps1        # v2.0 派活、快照、门禁与自动返工引擎
│       └── references/prompt-templates.md       # 4 套实战高质 JSON 工单模板
├── examples/
│   ├── csv-stats/                               # 演示 1：代码生成 + 只读保护 + 单元测试门禁
│   └── rework-demo/                             # 演示 2：门禁拦截 -> 同会话自动返工闭环
└── docs/
    └── TROUBLESHOOTING.md                       # 常见问题排查指南
```

---

## 安全声明与致谢

- **安全边界**：本工具仅通过 Windows 官方 UI Automation 与标准系统文件夹选择对话框操作用户本机可见窗口；绝不读取或转发账号凭据，绝不使用非公开接口，绝不自动同意任何权限审批弹窗。请始终只关联最小必要工作子目录，切勿关联个人主目录或包含密钥/隐私的目录。
- **排错参考**：遇到问题请查阅 [docs/TROUBLESHOOTING.md](./docs/TROUBLESHOOTING.md)。
- **致谢**：本项目受社区关于使用 Antigravity 调度官方 Gemini 桌面客户端任务模式读写本地文件夹的实践探索启发，在此基础上独立实现了 Windows 端完整目录关联、结构化工单、工作区白名单防越界、本地零额度质量门禁与同会话自动返工体系。
