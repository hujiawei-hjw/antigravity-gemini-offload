import json
import sys
import calc_stats


def main() -> None:
    res = calc_stats.summarize_csv("sample.csv")
    expected = {"count": 3, "avg_score": 90.0, "max_score": 100.0}
    if res != expected:
        print(f"FUNC_MISMATCH: got={res}, expected={expected}")
        sys.exit(1)

    with open("summary.json", "r", encoding="utf-8") as f:
        data = json.load(f)
    if data != expected:
        print(f"JSON_MISMATCH: got={data}, expected={expected}")
        sys.exit(1)

    print("VERIFY_RESULT_OK")


if __name__ == "__main__":
    main()
