# 高质量任务工单模板（`-SpecFile` JSON 参考）

将以下模板按实际任务填充后，保存至工作目录之外（如 `$env:TEMP\gemini-spec.json`），通过 `-SpecFile` 传入 `Invoke-GeminiTask.ps1`。

---

## 模板 1：独立工具脚本 / 样板代码（带语法 + 单元测试门禁）
```json
{
  "model": "Neon",
  "auto_select_model": true,
  "prompt": "参照已有代码风格，在 scripts/parse_logs.py 中实现 parse_log_file(path) 与 main() CLI 入口，解析输入日志并输出标准 JSON 统计。",
  "context_files": [
    "scripts/example_style.py",
    "data/sample.log"
  ],
  "expected_outputs": [
    "scripts/parse_logs.py"
  ],
  "allowed_write_paths": [
    "scripts/parse_logs.py"
  ],
  "read_only_paths": [
    "scripts/example_style.py",
    "data/sample.log",
    "tests/test_parse_logs.py"
  ],
  "constraints": [
    "仅使用 Python 标准库，不引入第三方依赖",
    "为所有公开函数添加类型注解和简洁中文 docstring"
  ],
  "acceptance_criteria": [
    "py -3 -m py_compile scripts/parse_logs.py 无报错",
    "运行 tests/test_parse_logs.py 全部通过"
  ],
  "forbid_placeholders": true,
  "verify_command": "py -3 -m unittest tests/test_parse_logs.py",
  "max_retries": 1
}
```

---

## 模板 2：批量数据清洗 / 格式转换（带 Schema 与行数门禁）
```json
{
  "model": "Neon",
  "auto_select_model": true,
  "prompt": "读取 raw/items.csv，去重并规范化日期为 YYYY-MM-DD，过滤 score 为空的异常行，输出干净的 clean/items.json（UTF-8，缩进 2 空格）。",
  "context_files": [
    "raw/items.csv",
    "schema/item_schema.md"
  ],
  "expected_outputs": [
    "clean/items.json"
  ],
  "allowed_write_paths": [
    "clean/items.json"
  ],
  "read_only_paths": [
    "raw/*",
    "schema/*"
  ],
  "constraints": [
    "严禁捏造或修改原始有效数值",
    "所有文本字段去除首尾空白"
  ],
  "forbid_placeholders": true,
  "verify_command": "py -3 -c \"import json; d=json.load(open('clean/items.json',encoding='utf-8')); assert isinstance(d,list) and len(d)>0\"",
  "max_retries": 1
}
```

---

## 模板 3：本地文献/资料粗提取与结构化整理
```json
{
  "model": "Neon",
  "auto_select_model": true,
  "prompt": "通读 notes/ 下所有 Markdown 笔记，按 template/summary_template.md 的表格字段提取每篇的核心方法、数据集、指标与局限，输出到 drafts/literature_table.md。",
  "context_files": [
    "template/summary_template.md"
  ],
  "expected_outputs": [
    "drafts/literature_table.md"
  ],
  "allowed_write_paths": [
    "drafts/literature_table.md"
  ],
  "read_only_paths": [
    "notes/*",
    "template/*"
  ],
  "constraints": [
    "仅基于 notes/ 中的原始记录提取，原文未提及的字段填「未报告」，严禁编造数据或引用",
    "保留英文论文标题、模型名与公式原样"
  ],
  "forbid_placeholders": true,
  "min_output_bytes": 200,
  "max_retries": 1
}
```

---

## 模板 4：TDD 接口填坑（Antigravity 定骨架与测试，Gemini 填实现）
```json
{
  "model": "Neon",
  "auto_select_model": true,
  "prompt": "根据 src/interfaces.py 中已定义的函数签名与 tests/test_core.py 的全部测试用例，完整实现 src/core_impl.py 中所有方法，使全部测试通过。",
  "context_files": [
    "src/interfaces.py",
    "tests/test_core.py"
  ],
  "expected_outputs": [
    "src/core_impl.py"
  ],
  "allowed_write_paths": [
    "src/core_impl.py"
  ],
  "read_only_paths": [
    "src/interfaces.py",
    "tests/*"
  ],
  "constraints": [
    "严禁修改函数签名或修改测试文件",
    "完整处理空输入与边界异常"
  ],
  "forbid_placeholders": true,
  "verify_command": "py -3 -m pytest tests/test_core.py -q",
  "max_retries": 1
}
```
