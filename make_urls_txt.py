#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make_urls_txt.py — ウィンドウでフォルダ＋URLを管理し urls.txt / catalog.json を自動更新

起動:
  python make_urls_txt.py
"""

from __future__ import annotations

import json
import re
import tkinter as tk
from pathlib import Path
from tkinter import messagebox, simpledialog, ttk

DEFAULT_FOLDER = "未分類"
ROOT = Path.cwd()
URLS_PATH = ROOT / "urls.txt"
CATALOG_PATH = ROOT / "catalog.json"


def extract_id(text: str):
    s = (text or "").strip()
    if not s:
        return None
    m = re.search(r"/status/(\d+)", s)
    if m:
        return m.group(1)
    if re.fullmatch(r"\d+", s):
        return s
    return None


def normalize_url(text: str):
    tid = extract_id(text)
    if not tid:
        return None
    s = text.strip()
    if s.startswith("http"):
        return s.split("?")[0].split("#")[0]
    return f"https://x.com/i/status/{tid}"


def parse_urls_txt(path: Path):
    if not path.exists():
        return []
    current = DEFAULT_FOLDER
    rows = []
    seen = set()
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            continue
        m = re.match(r"^#\s*folder\s*[:：]\s*(.+)$", line, re.I)
        if m:
            current = m.group(1).strip() or DEFAULT_FOLDER
            continue
        m = re.match(r"^#\s*folder\s+(.+)$", line, re.I)
        if m:
            current = m.group(1).strip() or DEFAULT_FOLDER
            continue
        m = re.match(r"^\[(.+)\]$", line)
        if m:
            current = m.group(1).strip() or DEFAULT_FOLDER
            continue
        if line.startswith("#"):
            continue
        url = normalize_url(line)
        if not url:
            continue
        tid = extract_id(url)
        if not tid or tid in seen:
            continue
        seen.add(tid)
        rows.append((url, current))
    return rows


def load_catalog(path: Path):
    if path.exists():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            folders = list(data.get("folders") or [])
            items = list(data.get("items") or [])
            if DEFAULT_FOLDER not in folders:
                folders.insert(0, DEFAULT_FOLDER)
            return folders, items
        except (json.JSONDecodeError, OSError):
            pass
    rows = parse_urls_txt(URLS_PATH)
    folders = [DEFAULT_FOLDER]
    items = []
    for url, folder in rows:
        if folder not in folders:
            folders.append(folder)
        items.append({"id": extract_id(url) or "", "url": url, "folder": folder})
    return folders, items


def write_urls_txt(path: Path, items):
    by = {}
    for it in items:
        f = it.get("folder") or DEFAULT_FOLDER
        by.setdefault(f, []).append(it["url"])
    keys = sorted([k for k in by if k != DEFAULT_FOLDER])
    if DEFAULT_FOLDER in by:
        keys.append(DEFAULT_FOLDER)
    lines = [
        "# urls.txt — GUI自動更新",
        "# folder: 名前 の下のURLがそのフォルダ",
        "",
    ]
    for folder in keys:
        lines.append(f"# folder: {folder}")
        for u in by[folder]:
            lines.append(u)
        lines.append("")
    path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")


def write_catalog(path: Path, folders, items):
    data = {"version": 1, "folders": folders, "items": items}
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Tweet URLs — フォルダ分け")
        self.geometry("640x480")
        self.minsize(520, 360)

        self.folders, self.items = load_catalog(CATALOG_PATH)
        if not self.folders:
            self.folders = [DEFAULT_FOLDER]

        top = ttk.Frame(self, padding=10)
        top.pack(fill="x")
        ttk.Label(top, text="フォルダ").pack(side="left")
        self.folder_var = tk.StringVar(value=self.folders[0])
        self.folder_combo = ttk.Combobox(
            top, textvariable=self.folder_var, values=self.folders, state="readonly", width=24
        )
        self.folder_combo.pack(side="left", padx=8)
        ttk.Button(top, text="フォルダ追加", command=self.add_folder).pack(side="left", padx=4)

        mid = ttk.Frame(self, padding=(10, 0, 10, 8))
        mid.pack(fill="x")
        ttk.Label(mid, text="URL").pack(anchor="w")
        row = ttk.Frame(mid)
        row.pack(fill="x", pady=4)
        self.url_var = tk.StringVar()
        self.url_entry = ttk.Entry(row, textvariable=self.url_var)
        self.url_entry.pack(side="left", fill="x", expand=True)
        self.url_entry.bind("<Return>", lambda e: self.add_url())
        ttk.Button(row, text="追加", command=self.add_url).pack(side="left", padx=(8, 0))

        body = ttk.Frame(self, padding=10)
        body.pack(fill="both", expand=True)
        ttk.Label(body, text="一覧（追加のたびに自動保存）").pack(anchor="w")
        cols = ("folder", "url")
        self.tree = ttk.Treeview(body, columns=cols, show="headings", selectmode="browse")
        self.tree.heading("folder", text="フォルダ")
        self.tree.heading("url", text="URL")
        self.tree.column("folder", width=120, stretch=False)
        self.tree.column("url", width=400, stretch=True)
        scroll = ttk.Scrollbar(body, orient="vertical", command=self.tree.yview)
        self.tree.configure(yscrollcommand=scroll.set)
        self.tree.pack(side="left", fill="both", expand=True, pady=6)
        scroll.pack(side="right", fill="y", pady=6)

        bottom = ttk.Frame(self, padding=10)
        bottom.pack(fill="x")
        ttk.Button(bottom, text="選択を削除", command=self.delete_selected).pack(side="left")
        ttk.Button(bottom, text="今すぐ保存", command=self.save).pack(side="left", padx=8)
        self.status = ttk.Label(bottom, text="")
        self.status.pack(side="left", padx=8)

        self.refresh_list()
        self.auto_save(initial=True)
        self.url_entry.focus_set()

    def refresh_folder_combo(self):
        self.folder_combo["values"] = self.folders
        if self.folder_var.get() not in self.folders:
            self.folder_var.set(self.folders[0])

    def refresh_list(self):
        self.tree.delete(*self.tree.get_children())
        for it in reversed(self.items):
            iid = it.get("id") or it["url"]
            self.tree.insert("", "end", iid=iid, values=(it.get("folder") or DEFAULT_FOLDER, it["url"]))

    def auto_save(self, initial=False):
        try:
            write_urls_txt(URLS_PATH, self.items)
            write_catalog(CATALOG_PATH, self.folders, self.items)
            msg = f"自動保存: {URLS_PATH.name} / {CATALOG_PATH.name}  ({len(self.items)}件)"
            self.status.configure(text=msg)
        except OSError as e:
            self.status.configure(text=f"保存失敗: {e}")
            messagebox.showerror("保存エラー", str(e))

    def save(self):
        self.auto_save()
        messagebox.showinfo("保存", f"保存しました\n{URLS_PATH}\n{CATALOG_PATH}")

    def add_folder(self):
        name = simpledialog.askstring("フォルダ追加", "新しいフォルダ名:", parent=self)
        if not name:
            return
        name = name.strip()
        if not name:
            return
        if name not in self.folders:
            self.folders.append(name)
            self.refresh_folder_combo()
            self.folder_var.set(name)
            self.auto_save()

    def add_url(self):
        url = normalize_url(self.url_var.get())
        if not url:
            messagebox.showwarning("URL", "ツイートURL（/status/数字）を入力してください")
            return
        tid = extract_id(url) or ""
        folder = self.folder_var.get().strip() or DEFAULT_FOLDER
        if folder not in self.folders:
            self.folders.append(folder)
            self.refresh_folder_combo()
        self.items = [it for it in self.items if it.get("id") != tid]
        self.items.append({"id": tid, "url": url, "folder": folder})
        self.url_var.set("")
        self.refresh_list()
        self.auto_save()
        self.url_entry.focus_set()

    def delete_selected(self):
        sel = self.tree.selection()
        if not sel:
            return
        iid = sel[0]
        self.items = [it for it in self.items if (it.get("id") or it["url"]) != iid]
        self.refresh_list()
        self.auto_save()


def main():
    app = App()
    app.mainloop()


if __name__ == "__main__":
    main()
