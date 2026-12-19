<p align="center">
  <img src="./assets/banner.svg" alt="Antigravity × Gemini Desktop Offload" width="100%" />
</p>

<h3 align="center">用 Antigravity 写项目舍不得烧额度？</h3>

<p align="center">
  装上它，让 <b>Antigravity 自动把简单重复的脏活累活甩给本机免费的官方 Gemini 桌面客户端干</b>，<br/>
  还自带<b>白名单防改坏 + 语法/单测质检 + 写错自动返工</b>，省下 60%+ 额度且质量不滑坡。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-11%2024H2%2B-0078D6?style=flat-square&logo=windows11&logoColor=white" alt="Windows 11 24H2+" />
  <img src="https://img.shields.io/badge/PowerShell-5.1%20Native-5391FE?style=flat-square&logo=powershell&logoColor=white" alt="PowerShell 5.1" />
  <img src="https://img.shields.io/badge/Model-Neon%20Locked-7C3AED?style=flat-square" alt="Model Neon Locked" />
  <img src="https://img.shields.io/badge/Quality%20Gate-4--Layer%20%2B%20Auto--Rework-10B981?style=flat-square" alt="Quality Gate" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-22C55E?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <b>简体中文</b> ·
  <a href="./README_EN.md">English</a> ·
  <a href="#-30-秒一键安装">30 秒一键安装</a> ·
  <a href="#-眼见为实写错自动返工演示">眼见为实</a> ·
  <a href="#-它是怎么做到省额度还不降质的">工作原理</a> ·
  <a href="./docs/TROUBLESHOOTING.md">常见问题</a>
</p>

---

## 🤔 这是什么？3 秒看懂

平时用 **Antigravity** 写代码、做数据清洗、整理文档时，**至少一半额度都白白烧在了机械重复的基础活上**（写样板代码、洗 CSV/JSON、补注释、提取长文要点……）。

与此同时，你电脑里装的**官方 Gemini 桌面客户端（任务模式）**其实是**免费且能直接读写本地文件夹**的——但自己手动切换去用又很烦，而且免费派活容易翻车：**乱改无关文件、偷偷留 `TODO` 敷衍、写完不跑测试**。

**`antigravity-gemini-offload` 一次性解决这两个痛点：**
> 安装一次，全项目生效。以后你在任何项目里用 Antigravity，它会自动把简单基础子任务打包成**高精度工单**丢给本机免费 Gemini 客户端（强制锁定高质 **Neon** 模型），干完立刻在本地**零额度跑 4 重质检**，不通过就自动叫它改对，最后 Antigravity 抽检交付。

---

## ⚡ 为什么不用普通方式？三方硬核对比

| 对比维度 | 全靠 Antigravity 硬干 | 手动丢给免费 Gemini 客户端 | 使用 `antigravity-gemini-offload` |
| --- | --- | --- | --- |
| **Antigravity 额度消耗** | ❌ 机械活也在狂烧额度 | ✅ 省额度，但要人工搬运 | ✅ **自动分流基础活，大幅省额度** |
| **会不会误改项目文件** | ✅ 可控 | ❌ 容易改坏不该动的代码 | ✅ **前后哈希快照 + 白名单防越界** |
| **产出质量与完整度** | ✅ 高 | ❌ 常留 `TODO`、漏字段、语法错 | ✅ **锁定 Neon + 占位符/语法/单测 4 重门禁** |
| **写错了怎么办** | ❌ 继续烧额度来回改 | ❌ 人工复制报错反复催 | ✅ **本地零额度自动拦截 + 同会话靶向返工** |
| **安全与权限边界** | ✅ 可控 | ⚠️ 容易误授权整个大目录 | ✅ **只关联最小子目录 + 绝不自动同意审批** |

---

## 🎯 哪些活自动外包，哪些活绝不外包？

安装后全局路由规则会自动按**三区任务分诊矩阵**把关，绝不为了省额度牺牲核心质量：

| 分诊级别 | 适合的任务类型 | 执行方式 |
| :--- | :--- | :--- |
| 🟢 **优先外包（省大头）** | 样板代码（CRUD / dataclass / mock 数据）、批量 CSV/JSON/MD 清洗转换、独立小脚本、注释与类型注解补全、本地资料要点初提取 | 自动打包结构化工单交给本机 Gemini（Neon）执行 + 本地 4 重门禁验收 |
| 🟡 **先定骨架再外包** | 中等复杂度模块、常规文档段落扩写 | Antigravity 先写好接口签名、参考样本与单元测试，再交给 Gemini 填实现直到测试全绿 |
| 🔴 **严禁外包（保底线）** | 顶层架构设计、强耦合重构、疑难 Bug 根因排查、核心算法/论文创新论点、`< 30` 行微改动、含密钥隐私目录 | **永远留在 Antigravity 亲自完成**，不碰外包 |

---

## 🛡️ 它是怎么做到「省额度还不降质」的？

<p align="center">
  <img src="./assets/workflow.svg" alt="4 步闭环质量门禁流水线" width="100%" />
</p>

- **🔒 模型底线锁定**：默认锁定官方客户端高质档位 **`Neon`**（兼容 `Neon` / `Neon 高`），防止误用轻量 `4 Hydrogen` 拉低产出质量。
- **🛡️ 作用域白名单（Scope Guard）**：派发前自动给工作目录拍 SHA-256 文件快照；完成后逐文件比对，擅自改动白名单外文件或只读文件立刻拦截。
- **🧪 本地零额度 4 重质量门禁**：不消耗 Antigravity 1 个 token，在本地依次校验 ① 改动范围、② 预期产物存在性及 `TODO/FIXME/待补充/省略` 占位符、③ `.json`/`.py`/`.ps1` 语法、④ 自定义验收命令（如 `pytest`）。
- **🔁 同会话靶向自动返工**：门禁未通过时，自动把精准报错项发回**当前同一 Gemini 会话**修复（默认最多 1 次）；若仍未通过则交回 Antigravity 亲自兜底。

---

## 🎬 眼见为实：写错自动返工演示

仓库内置了 `examples/rework-demo` 演示：工单故意省略 `schema_version` 字段，实测完整闭环如下（**全程 0 Antigravity 返工额度**）：

```text
1. 首轮派发 (Neon)  -> Gemini 读取 input.txt，生成 report.json（含 title / word_count）
2. 本地质量门禁拦截 -> verify_rework.py 报错: MISSING_REQUIRED_FIELD: report.json must contain "schema_version": "v2"
3. 同会话自动返工   -> 脚本安全结束上轮收尾，直接在当前会话发送精准修复单 (task-...-r1)
4. 复检全部通过     -> 返回 DONE (exit 0) | retries_used: 1 | VERIFY_REWORK_OK
```

最终返回的结构化结果摘要：

```json
{
  "event": "DONE",
  "model": "Neon",
  "changed_files": { "created": ["report.json"], "modified": [], "deleted": [] },
  "quality_gate": {
    "passed": true,
    "retries_used": 1,
    "checks": [
      { "name": "scope_guard", "passed": true },
      { "name": "expected_outputs", "passed": true },
      { "name": "syntax_check", "passed": true },
      { "name": "verify_command", "passed": true, "output": "VERIFY_REWORK_OK" }
    ]
  }
}
```

---

## 🚀 30 秒一键安装

> **环境要求**：Windows 11 `24H2` 及以上（`Build >= 26100`） · 已登录的官方中文版 [Gemini Windows 客户端](https://gemini.google/desktop/)（实测 `v1.29.2`） · 系统自带 PowerShell 5.1（无需改执行策略）

```powershell
git clone https://github.com/hujiawei-hjw/antigravity-gemini-offload.git
cd antigravity-gemini-offload
powershell.exe -NoProfile -File .\install.ps1
```

安装脚本会自动把规则与技能部署到 `%USERPROFILE%\.gemini\config\`（**不改动你已有的其他配置或 `skills.json`**）。**在 Antigravity 中开启新对话即可自动生效！**

### 装好后怎么用？
- **自动分流**：像平时一样在 Antigravity 做项目。首次要把某个项目的最小子目录接入 Gemini 客户端时，它会先向你确认路径；确认后，同项目后续简单基础任务自动外包 + 质检 + 抽检。
- **主动指定**：你也可以随时直接说：
  > 这部分批量清洗 / 样板代码交给本地 Gemini 客户端做。

### 想先跑两个内置示例试试效果？
```powershell
# 示例 1：高精度工单 + 只读文件保护 + Python/JSON/单元测试门禁
$d1 = Join-Path $env:TEMP 'ago-demo-csv'
Copy-Item -Recurse -Force .\examples\csv-stats $d1
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" `
  -Action run -Cwd $d1 -SpecFile (Join-Path $d1 'spec.json') -TimeoutSeconds 180

# 示例 2：体验「门禁拦截 -> 同会话靶向自动返工 -> 复检通过」
$d2 = Join-Path $env:TEMP 'ago-demo-rework'
Copy-Item -Recurse -Force .\examples\rework-demo $d2
powershell.exe -NoProfile -File "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1" `
  -Action run -Cwd $d2 -SpecFile (Join-Path $d2 'spec.json') -TimeoutSeconds 240
```

---

## 📚 进阶参考（点击展开）

<details>
<summary><b>1. 常用命令行子命令与退出码速查</b></summary>

```powershell
$runner = "$env:USERPROFILE\.gemini\config\skills\gemini-desktop-offload\scripts\Invoke-GeminiTask.ps1"

powershell.exe -NoProfile -File $runner -Action check                                        # 只读体检窗口与模型
powershell.exe -NoProfile -File $runner -Action status                                       # 查看活跃任务占用
powershell.exe -NoProfile -File $runner -Action dispatch -Cwd "<目录>" -SpecFile "<工单>"    # 仅派发不等待
powershell.exe -NoProfile -File $runner -Action watch -TaskId "<task_id>"                    # 审批处理后恢复监听
powershell.exe -NoProfile -File $runner -Action clear -TaskId "<task_id>"                    # 核实结束后清锁
powershell.exe -NoProfile -File $runner -Action selftest-gate -Cwd "<目录>" -SpecFile "<工单>" # 离线测试质量门禁
```

| 退出码 | 事件名 | 含义 |
| :---: | :--- | :--- |
| `0` | `DONE` / `DISPATCHED` / `CHECK_OK` / `STATUS` / `CLEAR` | 成功（`run` 模式下已自动清理隐藏回执与锁） |
| `20` | `APPROVAL_NEEDED` | 检测到客户端审批弹窗，已暂停等本人处理后用 `-Action watch` 恢复 |
| `21` | `QUALITY_GATE_FAILED` | 已达自动返工上限仍未过门禁，交由 Antigravity 接管修复 |
| `124` | `TIMEOUT` | 等待超时，保留锁供续查，禁止自动重发 |
| `1` | `BUSY` / `SEND_UNCERTAIN` / `INVALID_DONE` / `TASK_ERROR` / `ERROR` | 并发占用或异常，先运行 `-Action status` 核查 |

</details>

<details>
<summary><b>2. 仓库目录结构与卸载方法</b></summary>

```text
antigravity-gemini-offload/
├── assets/                                      # Hero Banner 与 4 步协同流程 SVG
├── install.ps1 / uninstall.ps1                  # 一键安装 / 卸载脚本
├── rules/gemini-desktop-offload.md              # 全局路由规则（三区任务分诊 + 质量铁律）
├── skills/gemini-desktop-offload/
│   ├── SKILL.md                                 # Antigravity 全局技能 SOP
│   ├── scripts/Invoke-GeminiTask.ps1            # v2.0 派活、快照、门禁与自动返工引擎
│   └── references/prompt-templates.md           # 4 套实战高质 JSON 工单模板
├── examples/
│   ├── csv-stats/                               # 示例 1：代码生成 + 只读保护 + 单测门禁
│   └── rework-demo/                             # 示例 2：门禁拦截 -> 同会话自动返工
└── docs/TROUBLESHOOTING.md                      # 常见问题排查指南
```

一键卸载：
```powershell
powershell.exe -NoProfile -File .\uninstall.ps1
# 追加 -RemoveState 可同时清理 %LOCALAPPDATA%\gemini-task-runner 状态目录
```

</details>

<details>
<summary><b>3. 安全边界声明与致谢</b></summary>

- **安全边界**：本工具仅通过 Windows 官方 UI Automation 与标准系统文件夹对话框操作本机可见窗口；不读取/转发任何账号凭据，不使用非公开接口，**绝不自动点击任何权限审批或「始终允许」按钮**；请始终仅关联最小必要子目录，切勿关联个人主目录或含密钥/隐私的目录。
- **排错参考**：遇到任何问题请查看 [docs/TROUBLESHOOTING.md](./docs/TROUBLESHOOTING.md)。
- **致谢**：本项目受社区关于使用 Antigravity 调度官方 Gemini 桌面客户端任务模式读写本地文件夹的实践启发，在此基础上独立实现了 Windows 端目录精确关联、结构化工单、工作区白名单防越界、本地零额度 4 重质量门禁与同会话自动返工体系。

</details>

---

<p align="center">
  如果这个工具帮你省下了不少 Antigravity 额度，欢迎点个 ⭐ <b>Star</b> 支持一下！
</p>
