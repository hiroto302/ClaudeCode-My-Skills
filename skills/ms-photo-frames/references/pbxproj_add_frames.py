#!/usr/bin/env python3
"""
project.pbxproj に PNG リソースを登録する (python3 標準ライブラリのみ)。

Xcode の "ファイルをドラッグして追加" と同じ 4 箇所を、過去コミット (3decc12e 等) と同じ
最小 diff で挿入する:
  1. PBXBuildFile section          : <BID> /* name.png in Resources */ = {isa = PBXBuildFile; fileRef = <FID> ...};
  2. PBXFileReference section      : <FID> /* name.png */ = {isa = PBXFileReference; lastKnownFileType = image.png; ...};
  3. PBXGroup                      : 親グループ配下にサブグループ (path = <Subdir>) を作り、children に <FID> を追加
  4. PBXResourcesBuildPhase.files  : <BID> /* name.png in Resources */,

使い方:
  python3 pbxproj_add_frames.py --pbxproj <path> --subdir <Subdir> --date <YYMMDD> \
      --files a.png b.png [--parent-group-uuid <UUID>] [--target MirrorSnap] \
      [--dry-run | --apply] [--verify]

  --subdir を省略すると親グループ直下に登録する。
  冪等: 既に登録済みの箇所はスキップし、欠けている箇所だけ挿入する。
"""
import argparse
import os
import re
import sys

DEFAULT_PARENT_GROUP = "FBE5A0142A2D739A00E0A9D5"  # Resources/Frames グループ
DEFAULT_TARGET = "MirrorSnap"
SALT_START = 0xAA


def die(msg, code=1):
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(code)


# MARK: - 解析ヘルパー

def find_line(lines, pattern, start=0, end=None, flags=0):
    """pattern (正規表現) に一致する最初の行番号を返す。無ければ -1。"""
    rx = re.compile(pattern, flags)
    end = len(lines) if end is None else end
    for i in range(start, end):
        if rx.search(lines[i]):
            return i
    return -1


def section_bounds(lines, name):
    b = find_line(lines, rf"^/\* Begin {re.escape(name)} section \*/$")
    e = find_line(lines, rf"^/\* End {re.escape(name)} section \*/$")
    if b < 0 or e < 0 or e <= b:
        die(f"section marker not found: {name}")
    return b, e


def block_bounds(lines, uuid, start, end):
    """`\\t\\t<uuid> /* ... */ = {` から対応する `\\t\\t};` までの範囲を返す。"""
    b = find_line(lines, rf"^\t\t{uuid} /\*.*\*/ = \{{$", start, end)
    if b < 0:
        return -1, -1
    e = find_line(lines, r"^\t\t\};$", b, end)
    if e < 0:
        die(f"block end not found for {uuid}")
    return b, e


def list_open_line(lines, key, b, e):
    """ブロック内の `\\t\\t\\t<key> = (` 行番号を返す。"""
    i = find_line(lines, rf"^\t\t\t{key} = \($", b, e)
    if i < 0:
        die(f"'{key} = (' not found in block at line {b + 1}")
    return i


def list_close_line(lines, open_idx, e):
    i = find_line(lines, r"^\t\t\t\);$", open_idx, e)
    if i < 0:
        die(f"list close not found after line {open_idx + 1}")
    return i


def resolve_resources_phase(lines, target_name):
    nb, ne = section_bounds(lines, "PBXNativeTarget")
    i = nb
    while True:
        i = find_line(lines, r"^\t\t[0-9A-F]{24} /\*.*\*/ = \{$", i + 1, ne)
        if i < 0:
            die(f"PBXNativeTarget named {target_name} not found")
        blk_end = find_line(lines, r"^\t\t\};$", i, ne)
        name_idx = find_line(lines, rf"^\t\t\tname = {re.escape(target_name)};$", i, blk_end)
        if name_idx < 0:
            i = blk_end
            continue
        bp_open = list_open_line(lines, "buildPhases", i, blk_end)
        bp_close = list_close_line(lines, bp_open, blk_end)
        for j in range(bp_open + 1, bp_close):
            m = re.match(r"^\t\t\t\t([0-9A-F]{24}) /\* Resources \*/,$", lines[j])
            if m:
                return m.group(1)
        die(f"Resources build phase not found in target {target_name}")


# MARK: - ID 生成

def make_id(date6, kind, nn, salt):
    return f"{date6}{kind}{nn:02X}000000000000{salt:02X}"


def allocate_ids(text, date6, count, need_group):
    """衝突しない SALT を探して (group_id, [(fid, bid), ...]) を返す。"""
    salt = SALT_START
    while salt <= 0xFF:
        ids = []
        gid = make_id(date6, "D1", 0, salt) if need_group else None
        for n in range(1, count + 1):
            ids.append((make_id(date6, "F1", n, salt), make_id(date6, "B1", n, salt)))
        candidates = [gid] if gid else []
        candidates += [x for pair in ids for x in pair]
        if all(c not in text for c in candidates):
            return gid, ids, salt
        salt += 1
    die("could not allocate unique object IDs (salt exhausted)")


# MARK: - メイン

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pbxproj", required=True)
    ap.add_argument("--subdir", default="", help="親グループ配下に作るサブグループ名 (= ディレクトリ名)。省略時は親直下")
    ap.add_argument("--date", required=True, help="YYMMDD (生成する ID の先頭に使う)")
    ap.add_argument("--files", nargs="+", required=True, help="PNG ファイル名 (basename)")
    ap.add_argument("--parent-group-uuid", default=DEFAULT_PARENT_GROUP)
    ap.add_argument("--target", default=DEFAULT_TARGET)
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true")
    mode.add_argument("--apply", action="store_true")
    ap.add_argument("--verify", action="store_true", help="--apply 後に再読込して登録数を検証する")
    args = ap.parse_args()

    if not re.fullmatch(r"[0-9]{6}", args.date):
        die("--date must be YYMMDD (6 digits)")
    if args.subdir and not re.fullmatch(r"[A-Za-z0-9_]+", args.subdir):
        die("--subdir must match [A-Za-z0-9_]+ (no quoting support)")
    names = []
    for f in args.files:
        base = os.path.basename(f)
        if not re.fullmatch(r"[A-Za-z0-9_]+\.png", base):
            die(f"file name must match [A-Za-z0-9_]+.png: {base}")
        if base in names:
            die(f"duplicate file in arguments: {base}")
        names.append(base)
    if not (args.dry_run or args.apply):
        args.dry_run = True

    with open(args.pbxproj, "r", encoding="utf-8", newline="") as fh:
        text = fh.read()
    if "\r" in text:
        die("CRLF line endings are not supported")
    lines = text.split("\n")

    # --- アンカー解決 ---
    bf_b, bf_e = section_bounds(lines, "PBXBuildFile")
    fr_b, fr_e = section_bounds(lines, "PBXFileReference")
    gr_b, gr_e = section_bounds(lines, "PBXGroup")
    rp_b, rp_e = section_bounds(lines, "PBXResourcesBuildPhase")

    pg_b, pg_e = block_bounds(lines, args.parent_group_uuid, gr_b, gr_e)
    if pg_b < 0:
        die(f"parent group {args.parent_group_uuid} not found")
    pg_children_open = list_open_line(lines, "children", pg_b, pg_e)
    pg_children_close = list_close_line(lines, pg_children_open, pg_e)

    phase_uuid = resolve_resources_phase(lines, args.target)
    ph_b, ph_e = block_bounds(lines, phase_uuid, rp_b, rp_e)
    if ph_b < 0:
        die(f"Resources phase block {phase_uuid} not found")
    ph_files_open = list_open_line(lines, "files", ph_b, ph_e)
    ph_files_close = list_close_line(lines, ph_files_open, ph_e)

    # --- サブグループの既存確認 ---
    group_uuid = None
    group_is_new = False
    if args.subdir:
        for j in range(pg_children_open + 1, pg_children_close):
            m = re.match(rf"^\t\t\t\t([0-9A-F]{{24}}) /\* {re.escape(args.subdir)} \*/,$", lines[j])
            if m:
                cand = m.group(1)
                cb, ce = block_bounds(lines, cand, gr_b, gr_e)
                if cb >= 0 and find_line(lines, rf"^\t\t\tpath = {re.escape(args.subdir)};$", cb, ce) >= 0:
                    group_uuid = cand
                break
        if group_uuid is None:
            group_is_new = True
    if group_uuid:
        tg_b, tg_e = block_bounds(lines, group_uuid, gr_b, gr_e)
        tg_children_open = list_open_line(lines, "children", tg_b, tg_e)
        tg_children_close = list_close_line(lines, tg_children_open, tg_e)
    else:
        # 親直下 (subdir なし) か、新規グループ
        tg_children_open, tg_children_close = (pg_children_open, pg_children_close) if not args.subdir else (-1, -1)

    # --- 各ファイルの既存状態 ---
    plan = []  # dict(name, fid, bid, need_fileref, need_buildfile, need_child, need_phase)
    fileref_rx = re.compile(r"^\t\t([0-9A-F]{24}) /\* (.+?) \*/ = \{isa = PBXFileReference;")
    existing_refs = {}
    for j in range(fr_b, fr_e):
        m = fileref_rx.match(lines[j])
        if m:
            existing_refs.setdefault(m.group(2), []).append(m.group(1))

    group_child_ids = set()
    if tg_children_open >= 0:
        for j in range(tg_children_open + 1, tg_children_close):
            m = re.match(r"^\t\t\t\t([0-9A-F]{24}) /\*", lines[j])
            if m:
                group_child_ids.add(m.group(1))

    need_new = []
    for name in names:
        fid = None
        refs = existing_refs.get(name, [])
        in_group = [r for r in refs if r in group_child_ids]
        if in_group:
            fid = in_group[0]
        elif refs:
            die(f"{name} is already registered in another group (ids: {', '.join(refs)}). "
                "Bundle resource names must be unique; rename the file.")
        plan.append({"name": name, "fid": fid, "bid": None})
        if fid is None:
            need_new.append(name)

    gid, new_ids, salt = allocate_ids(text, args.date, len(need_new), group_is_new)
    it = iter(new_ids)
    for p in plan:
        if p["fid"] is None:
            p["fid"], p["bid"] = next(it)
            p["need_fileref"] = p["need_child"] = True
        else:
            p["need_fileref"] = False
            p["need_child"] = p["fid"] not in group_child_ids
        # BuildFile の有無
        bf_rx = re.compile(rf"^\t\t([0-9A-F]{{24}}) /\* {re.escape(p['name'])} in Resources \*/ = \{{isa = PBXBuildFile; fileRef = {p['fid']} ")
        found = None
        for j in range(bf_b, bf_e):
            m = bf_rx.match(lines[j])
            if m:
                found = m.group(1)
                break
        if found:
            p["bid"] = found
            p["need_buildfile"] = False
        else:
            if p["bid"] is None:
                # 既存 fileref に対して buildfile だけ欠けている場合
                _, extra, _ = allocate_ids(text + "".join(x for q in plan for x in (q.get("fid") or "", q.get("bid") or "")),
                                           args.date, 1, False)
                p["bid"] = extra[0][1]
            p["need_buildfile"] = True
        # phase entry の有無
        p["need_phase"] = find_line(lines, rf"^\t\t\t\t{p['bid']} /\* {re.escape(p['name'])} in Resources \*/,$",
                                    ph_files_open, ph_files_close) < 0

    # --- 挿入内容を組み立て ---
    inserts = []  # (line_index, [lines], description)  行 index の "前" に挿入

    bf_lines = [f"\t\t{p['bid']} /* {p['name']} in Resources */ = {{isa = PBXBuildFile; fileRef = {p['fid']} /* {p['name']} */; }};"
                for p in plan if p["need_buildfile"]]
    if bf_lines:
        inserts.append((bf_e, bf_lines, "PBXBuildFile section"))

    fr_lines = [f"\t\t{p['fid']} /* {p['name']} */ = {{isa = PBXFileReference; lastKnownFileType = image.png; path = {p['name']}; sourceTree = \"<group>\"; }};"
                for p in plan if p["need_fileref"]]
    if fr_lines:
        inserts.append((fr_e, fr_lines, "PBXFileReference section"))

    child_lines = [f"\t\t\t\t{p['fid']} /* {p['name']} */," for p in plan if p["need_child"]]
    if group_is_new:
        block = [f"\t\t{gid} /* {args.subdir} */ = {{",
                 "\t\t\tisa = PBXGroup;",
                 "\t\t\tchildren = ("] + child_lines + [
                 "\t\t\t);",
                 f"\t\t\tpath = {args.subdir};",
                 "\t\t\tsourceTree = \"<group>\";",
                 "\t\t};"]
        inserts.append((gr_e, block, f"PBXGroup section (new group {args.subdir})"))
        inserts.append((pg_children_open + 1, [f"\t\t\t\t{gid} /* {args.subdir} */,"], "parent group children"))
    elif child_lines:
        inserts.append((tg_children_open + 1, child_lines, f"group children ({args.subdir or 'parent'})"))

    ph_lines = [f"\t\t\t\t{p['bid']} /* {p['name']} in Resources */," for p in plan if p["need_phase"]]
    if ph_lines:
        inserts.append((ph_files_open + 1, ph_lines, f"Resources build phase {phase_uuid}"))

    # --- 報告 ---
    print(f"PBXPROJ:{args.pbxproj}")
    print(f"PARENT_GROUP:{args.parent_group_uuid}|RESOURCES_PHASE:{phase_uuid}|TARGET:{args.target}")
    if args.subdir:
        print(f"GROUP:{args.subdir}|UUID:{gid if group_is_new else group_uuid}|STATUS:{'new' if group_is_new else 'existing'}")
    for p in plan:
        todo = [k for k in ("fileref", "buildfile", "child", "phase") if p[f"need_{k}"]]
        print(f"FILE:{p['name']}|FID:{p['fid']}|BID:{p['bid']}|INSERT:{','.join(todo) if todo else 'none'}")
    if not inserts:
        print("RESULT:no-op (already registered)")
        return 0
    total = sum(len(ls) for _, ls, _ in inserts)
    print(f"PLAN:{total} lines in {len(inserts)} locations (salt {salt:02X})")
    for idx, ls, desc in sorted(inserts, key=lambda t: t[0]):
        print(f"--- before line {idx + 1}: {desc}")
        for l in ls:
            print("+" + l)

    if args.dry_run:
        print("RESULT:dry-run (no changes written)")
        return 0

    # --- 適用 (後ろから挿入して行番号のずれを防ぐ) ---
    for idx, ls, _ in sorted(inserts, key=lambda t: t[0], reverse=True):
        lines[idx:idx] = ls
    tmp = args.pbxproj + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="") as fh:
        fh.write("\n".join(lines))
    os.replace(tmp, args.pbxproj)
    print(f"RESULT:applied {total} lines")

    if args.verify:
        with open(args.pbxproj, "r", encoding="utf-8") as fh:
            new_text = fh.read()
        ok = True
        for p in plan:
            fc = new_text.count(p["fid"])
            bc = new_text.count(p["bid"])
            status = "ok" if (fc == 3 and bc == 2) else "NG"
            if status == "NG":
                ok = False
            print(f"VERIFY:{p['name']}|FID_COUNT:{fc}(expect 3)|BID_COUNT:{bc}(expect 2)|{status}")
        if group_is_new:
            gc = new_text.count(gid)
            print(f"VERIFY:group {args.subdir}|GID_COUNT:{gc}(expect 2)|{'ok' if gc == 2 else 'NG'}")
            ok = ok and gc == 2
        if not ok:
            die("verification failed", 3)
        print("VERIFY:all ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
