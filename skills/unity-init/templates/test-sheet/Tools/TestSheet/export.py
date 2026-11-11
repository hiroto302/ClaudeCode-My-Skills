# /// script
# requires-python = ">=3.9"
# dependencies = ["openpyxl>=3.1", "pyyaml>=6"]
# ///
"""Docs/Test/TestCases.yaml を成果物一覧のテンプレートに流し込み、xlsx を書き出す。

使い方: uv run Tools/TestSheet/export.py [--source <yaml>] [--out <xlsx>]
"""

import argparse
import datetime
import re
from copy import copy
from pathlib import Path

import openpyxl
import yaml
from openpyxl.cell.cell import MergedCell
from openpyxl.formatting.formatting import ConditionalFormattingList
from openpyxl.formula.translate import Translator
from openpyxl.worksheet.cell_range import CellRange, MultiCellRange
from openpyxl.worksheet.formula import ArrayFormula

ROOT = Path(__file__).resolve().parents[2]
TEMPLATE = ROOT / "Docs/Test/QualityDeliverablesTemplate.xlsx"
SOURCE = ROOT / "Docs/Test/TestCases.yaml"
OUTPUT_DIR = ROOT / "Docs/Test/Output"

SHEET_REQ = "要件一覧"
SHEET_PLAN = "テスト計画書"
SHEET_CASE = "テスト仕様書（単体〜システムテスト）_テストケース"
SHEET_ACCEPT = "テスト仕様書（受け入れテスト）"
SHEET_REPORT = "テスト報告書"

# テンプレートの表の位置（先頭のデータ行, 用意されている行数）
REQ_TABLE = (7, 10)
PLAN_TABLE = (3, 10)
CASE_TABLE = (2, 40)
ACCEPT_FUNC_TABLE = (3, 10)
ACCEPT_NONFUNC_HEADER = 13  # 「非機能要件」の見出し行。機能の行を足すとこの行から下がずれる
ACCEPT_NONFUNC_OFFSET = 2  # 見出し行から非機能のデータ行までの差
ACCEPT_NONFUNC_ROWS = 10
REPORT_FIRST_ROW = 3

DATE_FORMAT = "yyyy/mm/dd"


def translate(value, origin, dest):
    """origin のセルの値を dest に置いたときの値。数式なら相対参照をずらす。"""
    if isinstance(value, ArrayFormula):
        return ArrayFormula(dest, Translator(value.text, origin).translate_formula(dest))
    if isinstance(value, str) and value.startswith("="):
        return Translator(value, origin).translate_formula(dest)
    return value


def shift_range(rng, at, n):
    """at 行目に n 行差し込んだあとの範囲。直前で終わる範囲は、差し込んだ行まで広げる（表の続きとみなす）。"""
    r = CellRange(str(rng))
    if r.min_row >= at:
        r.shift(row_shift=n)
    elif r.max_row >= at - 1:
        r.expand(down=n)
    return r


def insert_rows(ws, at, n):
    """openpyxl の insert_rows は結合セル・入力規則・条件付き書式・行の高さをずらさないので、まとめてずらす。"""
    if n <= 0:
        return
    heights = {r: d.height for r, d in ws.row_dimensions.items() if d.height is not None}
    ws.insert_rows(at, n)
    # 下にずれたセルの数式は元の行を指したままなので、ずれた分だけ直す（同じ行を参照する XLOOKUP など）
    for row in ws.iter_rows(min_row=at + n):
        for cell in row:
            if not isinstance(cell, MergedCell):
                cell.value = translate(cell.value, f"{cell.column_letter}{cell.row - n}", cell.coordinate)
    for r in sorted(heights, reverse=True):
        if r >= at:
            ws.row_dimensions[r + n].height = heights[r]
            ws.row_dimensions[r].height = None

    for mr in ws.merged_cells.ranges:
        if mr.min_row >= at:
            mr.shift(row_shift=n)

    for dv in ws.data_validations.dataValidation:
        dv.sqref = MultiCellRange([shift_range(r, at, n) for r in dv.sqref.ranges])

    shifted = ConditionalFormattingList()
    for cf in ws.conditional_formatting:
        sqref = " ".join(shift_range(r, at, n).coord for r in cf.sqref.ranges)
        for rule in cf.rules:
            shifted.add(sqref, rule)
    ws.conditional_formatting = shifted

    src = at - 1
    for row in range(at, at + n):
        copy_row(ws, src, row)


def copy_row(ws, src, dst):
    """書式・数式（行をずらして）・初期値・1行だけの結合セルを src 行から dst 行へ写す。"""
    for col in range(1, ws.max_column + 1):
        s = ws.cell(src, col)
        d = ws.cell(dst, col)
        if s.has_style:
            d._style = copy(s._style)
        d.value = translate(s.value, s.coordinate, d.coordinate)
    if ws.row_dimensions[src].height is not None:
        ws.row_dimensions[dst].height = ws.row_dimensions[src].height
    for mr in list(ws.merged_cells.ranges):
        if mr.min_row == mr.max_row == src:
            ws.merge_cells(start_row=dst, end_row=dst, start_column=mr.min_col, end_column=mr.max_col)


def ensure_rows(ws, first, capacity, needed):
    """表の行が足りなければ末尾に足し、使える行数を返す。"""
    extra = needed - capacity
    insert_rows(ws, first + capacity, extra)
    return max(capacity, needed)


def set_date(cell, value):
    if value in (None, ""):
        cell.value = None
        return
    if isinstance(value, str):
        value = datetime.date.fromisoformat(value)
    cell.value = value
    cell.number_format = DATE_FORMAT


def clear(ws, row, cols):
    for col in cols:
        ws[f"{col}{row}"].value = None


def write_requirements(wb, data):
    ws = wb[SHEET_REQ]
    meta = data.get("meta") or {}
    set_date(ws["H1"], meta.get("requirements_created"))
    ws["H2"].value = meta.get("requirements_author")

    items = data.get("requirements") or []
    first, capacity = REQ_TABLE
    rows = ensure_rows(ws, first, capacity, len(items))
    for i in range(rows):
        row = first + i
        clear(ws, row, "BCDE")
        if i >= len(items):
            continue
        req = items[i]
        ws[f"A{row}"].value = req["id"]
        ws[f"B{row}"].value = req.get("kind")
        ws[f"C{row}"].value = req.get("name")
        ws[f"D{row}"].value = req.get("detail")
        ws[f"E{row}"].value = req.get("status")


def write_plan(wb, data):
    ws = wb[SHEET_PLAN]
    meta = data.get("meta") or {}
    set_date(ws["L3"], meta.get("plan_created"))
    ws["L4"].value = meta.get("plan_author")

    items = data.get("viewpoints") or []
    first, capacity = PLAN_TABLE
    rows = ensure_rows(ws, first, capacity, len(items))
    for i in range(rows):
        row = first + i
        clear(ws, row, "BEI")
        for col in "FGH":
            ws[f"{col}{row}"].value = False
        if i >= len(items):
            continue
        vp = items[i]
        levels = vp.get("levels") or []
        ws[f"A{row}"].value = vp["id"]
        ws[f"B{row}"].value = vp.get("req")
        ws[f"E{row}"].value = vp.get("text")
        ws[f"F{row}"].value = "unit" in levels
        ws[f"G{row}"].value = "integration" in levels
        ws[f"H{row}"].value = "system" in levels
        ws[f"I{row}"].value = vp.get("priority")
    return rows


def write_cases(wb, data):
    ws = wb[SHEET_CASE]
    items = data.get("cases") or []
    first, capacity = CASE_TABLE
    rows = ensure_rows(ws, first, capacity, len(items))
    for i in range(rows):
        row = first + i
        clear(ws, row, "BDEFGHIKLMN")
        ws[f"J{row}"].value = "未実施"
        if i >= len(items):
            continue
        tc = items[i]
        category = (tc.get("category") or []) + [None, None, None]
        result = tc.get("result") or {}
        ws[f"A{row}"].value = tc["id"]
        ws[f"B{row}"].value = tc.get("vp")
        ws[f"D{row}"].value, ws[f"E{row}"].value, ws[f"F{row}"].value = category[:3]
        ws[f"G{row}"].value = tc.get("precondition")
        ws[f"H{row}"].value = tc.get("steps")
        ws[f"I{row}"].value = tc.get("expected")
        ws[f"J{row}"].value = result.get("status") or "未実施"
        ws[f"K{row}"].value = result.get("by")
        set_date(ws[f"L{row}"], result.get("date"))
        ws[f"M{row}"].value = result.get("bug")
        ws[f"N{row}"].value = result.get("note")
    return rows


def write_acceptance(wb, data):
    ws = wb[SHEET_ACCEPT]
    kinds = {r["id"]: r.get("kind") for r in data.get("requirements") or []}
    items = data.get("acceptance") or []
    func = [a for a in items if kinds.get(a["req"]) != "非機能"]
    nonfunc = [a for a in items if kinds.get(a["req"]) == "非機能"]

    first, capacity = ACCEPT_FUNC_TABLE
    rows = ensure_rows(ws, first, capacity, len(func))
    for i in range(rows):
        row = first + i
        clear(ws, row, "BFH")
        ws[f"E{row}"].value = "未実施"
        ws[f"G{row}"].value = "未実施"
        if i >= len(func):
            continue
        a = func[i]
        inner = a.get("inner") or {}
        client = a.get("client") or {}
        ws[f"B{row}"].value = a["req"]
        ws[f"E{row}"].value = inner.get("status") or "未実施"
        ws[f"F{row}"].value = inner.get("reason")
        ws[f"G{row}"].value = client.get("status") or "未実施"
        ws[f"H{row}"].value = client.get("reason")

    first = ACCEPT_NONFUNC_HEADER + (rows - capacity) + ACCEPT_NONFUNC_OFFSET
    rows = ensure_rows(ws, first, ACCEPT_NONFUNC_ROWS, len(nonfunc))
    for i in range(rows):
        row = first + i
        clear(ws, row, "BFG")
        ws[f"E{row}"].value = "未確認"
        if i >= len(nonfunc):
            continue
        a = nonfunc[i]
        ws[f"B{row}"].value = a["req"]
        ws[f"E{row}"].value = (a.get("inner") or {}).get("status") or "未確認"
        ws[f"F{row}"].value = ", ".join(a.get("cases") or [])
        ws[f"G{row}"].value = a.get("note")


def write_report(wb, plan_rows, case_rows):
    """テスト報告書は数式のまま残す。観点やケースが増えたぶん、集計の行と範囲だけ広げる。"""
    ws = wb[SHEET_REPORT]
    capacity = PLAN_TABLE[1]
    ensure_rows(ws, REPORT_FIRST_ROW, capacity, plan_rows)
    last = REPORT_FIRST_ROW + max(capacity, plan_rows) - 1
    total = last + 1
    for col in "CDEF":
        ws[f"{col}{total}"].value = f"=SUM({col}{REPORT_FIRST_ROW}:{col}{last})"
    ws[f"G{total}"].value = f'=IF(C{total}=0,"-",D{total}/C{total})'

    case_last = CASE_TABLE[0] + case_rows - 1
    if case_last > 80:
        for row in range(REPORT_FIRST_ROW, last + 1):
            for col in "CDE":
                cell = ws[f"{col}{row}"]
                cell.value = re.sub(r"\$([BJ])\$2:\$\1\$80", rf"$\1$2:$\1${case_last}", cell.value)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=SOURCE, help="読み込む yaml（省略時は Docs/Test/TestCases.yaml）")
    parser.add_argument("--out", type=Path, help="書き出し先（省略時は Docs/Test/Output/成果物一覧_<日付>.xlsx）")
    args = parser.parse_args()

    data = yaml.safe_load(args.source.read_text(encoding="utf-8")) or {}
    wb = openpyxl.load_workbook(TEMPLATE)
    write_requirements(wb, data)
    plan_rows = write_plan(wb, data)
    case_rows = write_cases(wb, data)
    write_acceptance(wb, data)
    write_report(wb, plan_rows, case_rows)

    out = args.out or OUTPUT_DIR / f"成果物一覧_{datetime.date.today():%Y%m%d}.xlsx"
    out.parent.mkdir(parents=True, exist_ok=True)
    wb.save(out)
    print(out)


if __name__ == "__main__":
    main()
