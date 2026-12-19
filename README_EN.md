<p align="center">
  <img src="./assets/banner.svg" alt="Antigravity × Gemini Desktop Offload" width="100%" />
</p>

<h3 align="center">Tired of burning Antigravity quota on boilerplate &amp; routine chores?</h3>

<p align="center">
  Automatically offload simple, repetitive tasks to the <b>free official Gemini Desktop App on Windows 11</b> —<br/>
  protected by <b>Neon model locking, SHA-256 scope guard, 4-layer local quality gates, and automatic targeted rework</b>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-11%2024H2%2B-0078D6?style=flat-square&logo=windows11&logoColor=white" alt="Windows 11 24H2+" />
  <img src="https://img.shields.io/badge/PowerShell-5.1%20Native-5391FE?style=flat-square&logo=powershell&logoColor=white" alt="PowerShell 5.1" />
  <img src="https://img.shields.io/badge/Model-Neon%20Locked-7C3AED?style=flat-square" alt="Model Neon Locked" />
  <img src="https://img.shields.io/badge/Quality%20Gate-4--Layer%20%2B%20Auto--Rework-10B981?style=flat-square" alt="Quality Gate" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-22C55E?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="./README.md">简体中文</a> ·
  <b>English</b> ·
  <a href="#-30-second-install">30s Install</a> ·
  <a href="#-live-demo-gate-intercept--auto-rework">Live Demo</a> ·
  <a href="#-how-it-keeps-quality-high">How It Works</a>
</p>

---

## 🤔 What Is This?

When building real projects with **Antigravity**, a huge chunk of your quota goes to mechanical tasks—boilerplate code, CSV/JSON cleaning, docstrings, or drafting tables from local notes. Meanwhile, Google's **official Gemini Desktop App (Tasks mode)** can directly read and write local folders at zero Antigravity quota cost.

However, naively delegating tasks to a separate client often leads to **modified unrelated files, `TODO` placeholders, broken syntax, and endless copy-pasting**.

**`antigravity-gemini-offload`** installs a global Antigravity Rule + Skill + PowerShell 5.1 UI Automation engine (`v2.0`) so Antigravity can safely delegate routine subtasks while enforcing strict local quality gates before anything reaches your codebase.

---

## ⚡ Quick Comparison

| Dimension | Antigravity Only | Manual Copy-Paste to Gemini | `antigravity-gemini-offload` |
| --- | --- | --- | --- |
| **Antigravity Quota** | ❌ High burn on chores | ✅ Free, but manual friction | ✅ **Auto-offloads routine tasks** |
| **Accidental File Edits** | ✅ Safe | ❌ Can touch unrelated files | ✅ **SHA-256 snapshot + write allowlist** |
| **Output Quality** | ✅ High | ❌ Often leaves `TODO`s / syntax bugs | ✅ **Neon lock + 4-layer local quality gate** |
| **When Something Fails** | ❌ Burns more quota | ❌ Manual back-and-forth | ✅ **Zero-quota auto-rework in same session** |
| **Security & Approvals** | ✅ Safe | ⚠️ Broad folder exposure | ✅ **Minimal subfolder + never auto-approves** |

---

## 🎯 Task Triage Matrix (Installed Globally)

- 🟢 **Auto-Offload**: Boilerplate/CRUD/mocks, batch CSV/JSON/Markdown cleaning, standalone utility scripts, comments/type hints, first-pass extraction from local notes.
- 🟡 **Scaffold Then Offload**: Antigravity writes interfaces, style examples, and unit tests first; Gemini fills the implementation until tests pass.
- 🔴 **Never Offload**: System architecture, tightly coupled refactoring, root-cause debugging, core algorithms/research claims, tiny edits (`< 30` lines), or directories containing secrets/credentials.

---

## 🛡️ How It Keeps Quality High

<p align="center">
  <img src="./assets/workflow.svg" alt="4-Step Offload and Quality Gate Workflow" width="100%" />
</p>

1. **Model Floor (`Neon`)**: Locks Gemini Desktop to `Neon` (supports `Neon` / `Neon 高`) and prevents silent fallback to lighter tiers.
2. **Structured Spec Contracts (`-SpecFile`)**: Passes context files, expected outputs, write allowlists, read-only locks, and acceptance criteria via JSON.
3. **Zero-Quota 4-Layer Local Quality Gate**:
   - **Scope Guard**: Compares pre/post SHA-256 file snapshots; rejects edits to read-only or unlisted files.
   - **Completeness & Placeholder Check**: Verifies all expected outputs exist, are non-empty, and contain no `TODO`/`FIXME`/`NotImplementedError` stubs.
   - **Built-in Syntax Checks**: Validates `.json`, `.py` (`py_compile`), and `.ps1` (PowerShell Parser).
   - **Custom Verification (`-VerifyCommand`)**: Runs `pytest`, `unittest`, or any custom script inside the working directory.
4. **Targeted Auto-Rework (Max 1 Retry)**: On gate failure, sends the exact error list back into the **same Gemini session** (0 Antigravity tokens). If it still fails, exits with code `21` (`QUALITY_GATE_FAILED`) and hands full diff/error context back to Antigravity.

---

## 🎬 Live Demo: Gate Intercept → Auto-Rework

Included in [`examples/rework-demo`](./examples/rework-demo): the initial spec intentionally omits `schema_version`:

```text
1. Round 1 (Neon)       -> Gemini writes report.json (title + word_count)
2. Local Quality Gate   -> verify_rework.py fails: MISSING_REQUIRED_FIELD: "schema_version": "v2"
3. Same-Session Rework  -> Runner sends exact error to same Gemini tab (task-...-r1)
4. Re-check Passes      -> DONE (exit 0) | retries_used: 1 | VERIFY_REWORK_OK
```

---

## 🚀 30-Second Install

**Requirements**: Windows 11 `24H2+` (`Build >= 26100`), official **Chinese UI** [Gemini Windows Desktop App](https://gemini.google/desktop/) (tested on `v1.29.2`, signed in with local folder Tasks enabled), built-in Windows PowerShell 5.1.

```powershell
git clone https://github.com/hujiawei-hjw/antigravity-gemini-offload.git
cd antigravity-gemini-offload
powershell.exe -NoProfile -File .\install.ps1
```

This installs the rule and skill into `%USERPROFILE%\.gemini\config\` without touching your existing rules or `skills.json`. Open a new Antigravity conversation to activate.

To uninstall:
```powershell
powershell.exe -NoProfile -File .\uninstall.ps1
```

---

## Security & License

- Uses only official Windows UI Automation and standard Win32 folder dialogs; never reads credentials, never uses private APIs, and **never clicks approval / "Always allow" buttons automatically**.
- Licensed under the [MIT License](./LICENSE).
