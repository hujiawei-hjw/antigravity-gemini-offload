import json
import sys


def main() -> None:
    with open("report.json", "r", encoding="utf-8") as f:
        data = json.load(f)

    if data.get("title") != "Project Alpha 2026" or data.get("word_count") != 3:
        print(f"BASIC_FIELD_ERROR: got={data}")
        sys.exit(1)

    if data.get("schema_version") != "v2":
        print('MISSING_REQUIRED_FIELD: report.json must contain "schema_version": "v2"')
        sys.exit(1)

    print("VERIFY_REWORK_OK")


if __name__ == "__main__":
    main()
