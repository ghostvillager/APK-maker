#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""urls.txt のフォルダ指定を、既存 archive/data に反映する（再取得なし）。"""
from __future__ import annotations
import json, re, sys
from pathlib import Path

DEFAULT = "未分類"

def parse_folder(line: str):
    s = line.strip()
    m = re.match(r"^#\s*folder\s*[:：]\s*(.+)$", s, re.I)
    if m: return m.group(1).strip() or DEFAULT
    m = re.match(r"^#\s*folder\s+(.+)$", s, re.I)
    if m: return m.group(1).strip() or DEFAULT
    m = re.match(r"^\[(.+)\]$", s)
    if m: return m.group(1).strip() or DEFAULT
    return None

def extract_id(line: str):
    s = line.strip()
    if not s or s.startswith("#"):
        return None
    m = re.search(r"/status/(\d+)", s)
    if m: return m.group(1)
    if re.fullmatch(r"\d+", s): return s
    return None

def safe_name(name: str) -> str:
    return re.sub(r'[<>:"/\\|?*]', "_", name).strip()[:80] or "folder"

def main():
    root = Path.cwd()
    urls = root / "urls.txt"
    data = root / "archive" / "data"
    bookmarks_path = data / "bookmarks.json"
    if not urls.exists() or not bookmarks_path.exists():
        print("urls.txt と archive/data/bookmarks.json が必要です")
        sys.exit(1)

    current = DEFAULT
    id_folder = {}
    for raw in urls.read_text(encoding="utf-8").splitlines():
        f = parse_folder(raw)
        if f is not None:
            current = f
            continue
        tid = extract_id(raw)
        if tid:
            id_folder[tid] = current

    items = json.loads(bookmarks_path.read_text(encoding="utf-8"))
    for it in items:
        tid = str(it.get("id", ""))
        if tid in id_folder:
            it["folder"] = id_folder[tid]
        else:
            it.setdefault("folder", DEFAULT)

    bookmarks_path.write_text(json.dumps(items, ensure_ascii=False, indent=2), encoding="utf-8")

    by = {}
    for it in items:
        by.setdefault(it.get("folder") or DEFAULT, []).append(it)
    folders = sorted(by.keys())
    data.mkdir(parents=True, exist_ok=True)
    (data / "folders.json").write_text(json.dumps(folders, ensure_ascii=False, indent=2), encoding="utf-8")
    fdir = data / "folders"
    fdir.mkdir(parents=True, exist_ok=True)
    for name, rows in by.items():
        (fdir / f"{safe_name(name)}.json").write_text(
            json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    print("フォルダ反映完了:", ", ".join(folders))
    print("件数:", len(items))
    print("必要なら: wrangler pages deploy archive --project-name tweet-archive-cgv --commit-dirty=true")

if __name__ == "__main__":
    main()
