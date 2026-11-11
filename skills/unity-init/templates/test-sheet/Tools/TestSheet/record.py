# /// script
# requires-python = ">=3.9"
# dependencies = ["pyyaml>=6"]
# ///
"""テストの実施結果を Docs/Test/TestCases.yaml の各ケースの result に書き込む。

使い方: uv run Tools/TestSheet/record.py <results.json> [--source <yaml>]
JSON の形: {"TC010": {"status": "OK", "by": "Claude（EditMode）", "date": "2026-10-23", "bug": "", "note": ""}}
"""

import argparse
import json
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Docs/Test/TestCases.yaml"

STATUSES = {"未実施", "OK", "NG", "保留", "DROP"}
RESULT_KEYS = ("status", "by", "date", "bug", "note")


def result_line(indent, result):
    """result の1行。yaml 全体を書き直すとコメントや書き方が崩れるので、この行だけを作って差し替える。"""
    fields = {k: str(result[k]) for k in RESULT_KEYS if result.get(k) not in (None, "")}
    body = yaml.safe_dump(fields, allow_unicode=True, default_flow_style=True, width=100000, sort_keys=False).strip()
    return f"{indent}result: {body}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("results", type=Path)
    parser.add_argument("--source", type=Path, default=SOURCE)
    args = parser.parse_args()

    results = json.loads(args.results.read_text(encoding="utf-8"))
    lines = args.source.read_text(encoding="utf-8").splitlines(keepends=True)

    errors = []
    for case_id, result in results.items():
        if result.get("status") not in STATUSES:
            errors.append(f"{case_id}: status が不正です（{result.get('status')}）")
        unknown = set(result) - set(RESULT_KEYS)
        if unknown:
            errors.append(f"{case_id}: 知らないキーがあります（{', '.join(sorted(unknown))}）")

    # ケースの開始行（- id: TC001）から、次のケースまでの中の result: の行を探す
    targets = {}
    current = None
    for i, line in enumerate(lines):
        m = re.match(r"^- id: (\S+)\s*$", line)
        if m:
            current = m.group(1)
            continue
        m = re.match(r"^(\s+)result:", line)
        if m and current in results:
            targets[current] = (i, m.group(1))
    for case_id in results:
        if case_id not in targets:
            errors.append(f"{case_id}: yaml にケース（result の行）が見つかりません")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)

    for case_id, (i, indent) in targets.items():
        lines[i] = result_line(indent, results[case_id]) + "\n"
    args.source.write_text("".join(lines), encoding="utf-8")
    print(f"{len(targets)} 件を記録しました")


if __name__ == "__main__":
    main()
