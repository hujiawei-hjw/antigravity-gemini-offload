实现 calc_stats.py：
1. 定义函数 summarize_csv(csv_path: str) -> dict，读取含 name,score 列的 CSV，返回：
   {"count": int, "avg_score": float, "max_score": float}（avg_score 与 max_score 保留两位小数）。
2. 使用 summarize_csv('sample.csv') 计算结果，并写入同目录 summary.json（UTF-8，缩进 2 空格）。
