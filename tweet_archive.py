#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tweet_archive.py — ツイート取得〜archive生成〜（任意で）Pagesデプロイまで1ファイル

使い方（一発）:
  python tweet_archive.py
  ※ wrangler login 済みなら取得後に自動デプロイ
  ※ ローカルだけ: python tweet_archive.py --no-deploy

同じフォルダに urls.txt（1行1URL）を置く。

依存: 標準ライブラリのみ（--deploy 時のみ Node/wrangler が必要）
"""

from __future__ import annotations

import argparse
import os
import json
import re
import shutil
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

USER_AGENT = "tweet-archive-self/1.1"
TIMEOUT = 45
SLEEP = 0.8
SSL_CTX = ssl.create_default_context()

# 複数エンドポイントを順に試す（404や一時障害に強くする）
API_CANDIDATES = [
    "https://api.fxtwitter.com/status/{id}",
    "https://api.fxtwitter.com/i/status/{id}",
    "https://api.fxtwitter.com/2/status/{id}",
    "https://api.vxtwitter.com/status/{id}",
]


def http_get(url: str, binary: bool = False) -> bytes | str | None:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": USER_AGENT, "Accept": "*/*"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT, context=SSL_CTX) as res:
            data = res.read()
            return data if binary else data.decode("utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        print(f"  [!] HTTP {e.code}: {url[:100]}")
    except urllib.error.URLError as e:
        print(f"  [!] URLエラー: {e.reason}")
    except Exception as e:
        print(f"  [!] エラー: {e}")
    return None


def http_get_json(url: str) -> dict[str, Any] | None:
    text = http_get(url, binary=False)
    if text is None:
        return None
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        print("  [!] JSON解析失敗")
        return None


def extract_id(line: str) -> str | None:
    line = line.strip()
    if not line or line.startswith("#"):
        return None
    m = re.search(r"/status/(\d+)", line)
    if m:
        return m.group(1)
    if re.fullmatch(r"\d+", line):
        return line
    return None


def load_ids(path: Path) -> list[str]:
    if not path.exists():
        print(f"URLファイルがありません: {path}")
        print("1行に1つツイートURLを書いてください。")
        sys.exit(1)
    ids: list[str] = []
    seen: set[str] = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        tid = extract_id(line)
        if tid and tid not in seen:
            seen.add(tid)
            ids.append(tid)
    return ids


def pick_tweet_object(data: dict[str, Any]) -> dict[str, Any] | None:
    """Fx / vx のレスポンス差を吸収して tweet 相当の dict を返す。"""
    if not isinstance(data, dict):
        return None

    # fxtwitter v1風
    if isinstance(data.get("tweet"), dict):
        return data["tweet"]

    # fxtwitter /2/status
    if isinstance(data.get("status"), dict) and (
        data["status"].get("text") is not None or data["status"].get("id")
    ):
        st = dict(data["status"])
        if not st.get("author") and isinstance(data.get("author"), dict):
            st["author"] = data["author"]
        return st

    # vxtwitter はフラット
    if data.get("text") is not None and (data.get("tweetID") or data.get("id") or data.get("conversationID")):
        author_name = data.get("user_name") or data.get("username") or ""
        handle = data.get("user_screen_name") or data.get("username") or ""
        media_urls = []
        if data.get("mediaURLs"):
            media_urls = list(data["mediaURLs"])
        elif data.get("media_extended"):
            media_urls = [m.get("url") for m in data["media_extended"] if m.get("url")]

        photos = [{"url": u} for u in media_urls if not str(u).split("?")[0].endswith(".mp4")]
        videos = []
        for u in media_urls:
            if str(u).split("?")[0].endswith(".mp4"):
                videos.append({"url": u, "variants": [{"url": u, "content_type": "video/mp4", "bitrate": 1}]})

        return {
            "id": str(data.get("tweetID") or data.get("id") or data.get("conversationID")),
            "url": data.get("tweetURL") or data.get("url") or "",
            "text": data.get("text") or "",
            "created_at": data.get("date") or "",
            "author": {"name": author_name, "screen_name": handle},
            "media": {"photos": photos, "videos": videos, "all": [{"url": u} for u in media_urls]},
        }

    return None


def fetch_one(tid: str) -> dict[str, Any] | None:
    last_err = None
    for tmpl in API_CANDIDATES:
        url = tmpl.format(id=tid)
        data = http_get_json(url)
        if not data:
            last_err = "no data"
            continue
        tweet = pick_tweet_object(data)
        if not tweet:
            last_err = "bad shape"
            continue
        text = tweet.get("text") or tweet.get("full_text")
        if text is None and not tweet.get("id"):
            last_err = "empty"
            continue
        # 成功
        if not tweet.get("id"):
            tweet["id"] = tid
        return tweet
    print(f"  [!] すべて失敗: {tid} ({last_err}) — 削除/鍵垢/地域制限の可能性")
    return None


def collect_media(tweet: dict[str, Any]) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    media = tweet.get("media") or {}

    for p in media.get("photos") or []:
        u = p.get("url") or p.get("image")
        if u:
            out.append({"type": "photo", "url": u})

    for v in media.get("videos") or []:
        u = None
        variants = v.get("variants") or []
        mp4s = [
            x
            for x in variants
            if "mp4" in str(x.get("content_type", "")).lower()
            or str(x.get("url", "")).split("?")[0].endswith(".mp4")
        ]
        if mp4s:
            mp4s.sort(key=lambda x: x.get("bitrate") or 0, reverse=True)
            u = mp4s[0].get("url")
        if not u:
            u = v.get("url") or v.get("thumbnail_url")
        if u:
            t = "video" if ".mp4" in u.split("?")[0].lower() else "photo"
            out.append({"type": t, "url": u})

    for m in media.get("all") or []:
        u = m.get("url")
        if not u or any(x["url"] == u for x in out):
            continue
        t = m.get("type") or "photo"
        if t not in ("photo", "video", "gif"):
            t = "photo"
        out.append({"type": t, "url": u})

    return out


def ext_from_url(url: str, media_type: str) -> str:
    path = urlparse(url).path.lower()
    for e in (".mp4", ".mov", ".webm", ".jpg", ".jpeg", ".png", ".webp", ".gif"):
        if path.endswith(e):
            return e
    return ".mp4" if media_type == "video" else ".jpg"


def normalize(
    tweet: dict[str, Any], tid: str, local_paths: list[str], source_urls: list[str]
) -> dict[str, Any]:
    author = tweet.get("author") or {}
    return {
        "id": str(tweet.get("id") or tid),
        "url": tweet.get("url") or f"https://x.com/i/status/{tid}",
        "text": tweet.get("text") or tweet.get("full_text") or "",
        "date": tweet.get("created_at") or tweet.get("date") or "",
        "author": author.get("name") or "",
        "handle": author.get("screen_name") or author.get("username") or "",
        "images": local_paths,
        "source_media": source_urls,
    }


VIEWER_HTML = r"""<!DOCTYPE html>
<html lang="ja">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Tweet Archive</title>
  <style>
    :root{--bg:#0f1419;--card:#1a2332;--text:#e7e9ea;--muted:#8b98a5;--accent:#1d9bf0;--border:#2f3336}
    *{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:var(--bg);color:var(--text);line-height:1.5}
    header{position:sticky;top:0;z-index:10;background:rgba(15,20,25,.92);backdrop-filter:blur(8px);border-bottom:1px solid var(--border);padding:12px 16px}
    h1{margin:0 0 8px;font-size:1.1rem}
    input[type=search]{width:100%;max-width:480px;padding:10px 12px;border-radius:999px;border:1px solid var(--border);background:var(--card);color:var(--text);outline:none}
    input[type=search]:focus{border-color:var(--accent)}
    .meta{color:var(--muted);font-size:.85rem;margin-top:6px}
    main{max-width:720px;margin:0 auto;padding:16px}
    .card{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:14px;margin-bottom:12px}
    .author{font-weight:700}.handle,.date{color:var(--muted);font-size:.9rem}
    .text{white-space:pre-wrap;word-break:break-word;margin:8px 0}
    .media{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:6px;margin-top:8px}
    .media img,.media video{width:100%;border-radius:8px;background:#000;display:block;max-height:420px}
    a.orig{color:var(--accent);font-size:.85rem;text-decoration:none}a.orig:hover{text-decoration:underline}
    .empty,.error{text-align:center;color:var(--muted);padding:40px 16px}
  </style>
</head>
<body>
  <header>
    <h1>Tweet Archive</h1>
    <input type="search" id="q" placeholder="本文・作者・ハンドルで検索" autocomplete="off" />
    <div class="meta" id="stats">読み込み中…</div>
  </header>
  <main id="list"></main>
  <script>
    const listEl=document.getElementById("list"),statsEl=document.getElementById("stats"),qEl=document.getElementById("q");
    let items=[];
    const esc=s=>String(s).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
    const src=p=>{if(!p)return"";return/^https?:\/\//i.test(p)?p:p.replace(/^\//,"")};
    const isVideo=u=>/\.(mp4|webm|mov)($|\?)/i.test(u||"");
    function render(filter){
      const f=(filter||"").trim().toLowerCase();
      const filtered=!f?items:items.filter(it=>[it.text,it.author,it.handle,it.id].join(" ").toLowerCase().includes(f));
      statsEl.textContent=f?`${filtered.length} / ${items.length} 件`:`${items.length} 件`;
      if(!filtered.length){listEl.innerHTML='<div class="empty">該当なし</div>';return}
      listEl.innerHTML=filtered.map(it=>{
        const media=(it.images||[]).map(u=>{
          const s=esc(src(u));
          return isVideo(u)?`<video controls preload="metadata" src="${s}"></video>`
            :`<a href="${s}" target="_blank" rel="noopener"><img src="${s}" loading="lazy" alt="" /></a>`;
        }).join("");
        return `<article class="card"><div><span class="author">${esc(it.author||"")}</span>
          <span class="handle">@${esc(it.handle||"")}</span>
          <span class="date"> · ${esc(it.date||"")}</span></div>
          <div class="text">${esc(it.text||"")}</div>
          ${media?`<div class="media">${media}</div>`:""}
          <a class="orig" href="${esc(it.url||"#")}" target="_blank" rel="noopener">元ツイート</a></article>`;
      }).join("");
    }
    fetch("data/bookmarks.json",{cache:"no-cache"}).then(r=>{
      if(!r.ok)throw new Error("bookmarks.json を読めません");return r.json();
    }).then(data=>{items=Array.isArray(data)?data:[];render("")})
    .catch(e=>{statsEl.textContent="エラー";listEl.innerHTML=`<div class="error">${esc(e.message)}</div>`});
    qEl.addEventListener("input",()=>render(qEl.value));
  </script>
</body>
</html>
"""


def save_media(
    tid: str, media: list[dict[str, str]], images_dir: Path, download: bool
) -> list[str]:
    paths: list[str] = []
    for idx, m in enumerate(media):
        url = m["url"]
        if not download:
            paths.append(url)
            continue
        ext = ext_from_url(url, m.get("type") or "photo")
        name = f"{tid}_{idx}{ext}"
        dest = images_dir / name
        if dest.exists() and dest.stat().st_size > 0:
            paths.append(f"images/{name}")
            continue
        print(f"    DL: {name}")
        blob = http_get(url, binary=True)
        if not blob:
            paths.append(url)
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(blob)
        paths.append(f"images/{name}")
    return paths


def wrangler_cmd_base() -> list[str]:
    """優先: グローバル wrangler → なければ npx。Windows は .cmd 実体を使う。"""
    for name in ("wrangler.cmd", "wrangler", "npx.cmd", "npx"):
        path = shutil.which(name)
        if not path:
            continue
        low = Path(path).name.lower()
        if low.startswith("wrangler"):
            return [path]
        if low.startswith("npx"):
            return [path, "--yes", "wrangler"]
    return []


def wrangler_available() -> bool:
    return bool(wrangler_cmd_base())


def run_cmd(args: list[str], capture: bool = False) -> subprocess.CompletedProcess:
    """Windows でも npm 系 .cmd を確実に実行する。"""
    if sys.platform == "win32":
        line = subprocess.list2cmdline(args)
        if capture:
            return subprocess.run(
                line, shell=True, capture_output=True, text=True, timeout=180
            )
        return subprocess.run(line, shell=True)
    if capture:
        return subprocess.run(args, capture_output=True, text=True, timeout=180)
    return subprocess.run(args)


def wrangler_logged_in() -> bool:
    """ログイン済みか whoami で判定。"""
    base = wrangler_cmd_base()
    if not base:
        return False
    try:
        r = run_cmd(base + ["whoami"], capture=True)
        out = ((r.stdout or "") + "\n" + (r.stderr or "")).lower()
        if "not authenticated" in out or "not logged in" in out or "please login" in out:
            return False
        if r.returncode != 0:
            return False
        return True
    except Exception:
        return False


def run_wrangler_login(base: list[str]) -> bool:
    """ブラウザで login。成功なら True。"""
    print("Cloudflare: wrangler login を実行します（ブラウザが開きます）")
    print("許可が終わるとここに戻ります…")
    try:
        r = run_cmd(base + ["login"], capture=False)
        code = r.returncode
    except Exception as e:
        print(f"[!] login 実行失敗: {e}")
        return False
    if code != 0:
        print("[!] login が完了しませんでした（キャンセルの可能性）")
        return False
    time.sleep(1)
    print("Cloudflare: login 完了")
    return True


def run_cmd_env(
    args: list[str], capture: bool = False, extra_env: dict[str, str] | None = None
) -> subprocess.CompletedProcess:
    """CI=1 を付けて非対話実行しやすくする。"""
    env = os.environ.copy()
    env.setdefault("CI", "1")
    env.setdefault("WRANGLER_SEND_METRICS", "false")
    if extra_env:
        env.update(extra_env)
    if sys.platform == "win32":
        line = subprocess.list2cmdline(args)
        if capture:
            return subprocess.run(
                line, shell=True, capture_output=True, text=True, timeout=300, env=env
            )
        return subprocess.run(line, shell=True, env=env)
    if capture:
        return subprocess.run(args, capture_output=True, text=True, timeout=300, env=env)
    return subprocess.run(args, env=env)


def ensure_pages_project(base: list[str], project: str) -> None:
    """プロジェクトが無ければ作成を試みる（既存なら無視）。"""
    create = base + [
        "pages",
        "project",
        "create",
        project,
        "--production-branch",
        "main",
    ]
    print("Pages プロジェクト確認/作成:", project)
    try:
        r = run_cmd_env(create, capture=True)
        out = ((r.stdout or "") + "\n" + (r.stderr or "")).lower()
        if r.returncode == 0:
            print("プロジェクト準備完了")
        elif "already" in out or "exist" in out:
            print("プロジェクトは既に存在します")
        else:
            msg = (r.stdout or r.stderr or "")[:400]
            if msg.strip():
                print("プロジェクト作成の応答:", msg)
    except Exception as e:
        print(f"プロジェクト作成スキップ: {e}")


def deploy_pages(out: Path, project: str) -> int:
    """login が必要なら自動で login → project作成 → deploy。成功で 0。"""
    base = wrangler_cmd_base()
    if not base:
        print("[!] npx / wrangler が見つかりません。")
        print("    先に: npm install -g wrangler")
        return 1

    logged = wrangler_logged_in()
    if logged:
        print("Cloudflare: ログイン済みと判定")
    else:
        print("Cloudflare: ログイン状態が不明 → 先にデプロイを試します")

    ensure_pages_project(base, project)

    cmd = base + [
        "pages",
        "deploy",
        str(out),
        "--project-name",
        project,
    ]
    shown = subprocess.list2cmdline(cmd) if sys.platform == "win32" else " ".join(cmd)
    print("デプロイ実行:", shown)
    try:
        r = run_cmd_env(cmd, capture=False)
        code = r.returncode
    except FileNotFoundError:
        print("[!] wrangler を実行できません。PATH を確認してください。")
        return 1
    except Exception as e:
        print(f"[!] デプロイ実行エラー: {e}")
        return 1

    if code == 0:
        return 0

    print("デプロイ失敗 → login を自動実行して再試行します")
    if not run_wrangler_login(base):
        return 2
    ensure_pages_project(base, project)
    print("デプロイ再実行")
    try:
        r2 = run_cmd_env(cmd, capture=False)
        return r2.returncode
    except Exception as e:
        print(f"[!] 再デプロイ失敗: {e}")
        return 1


def main() -> None:
    ap = argparse.ArgumentParser(description="ツイート取得〜archive生成（任意でPagesデプロイ）")
    ap.add_argument("--urls", default="urls.txt", help="URL一覧")
    ap.add_argument("--out", default="archive", help="出力ディレクトリ")
    ap.add_argument("--no-media", action="store_true", help="メディアをDLしない")
    ap.add_argument("--sleep", type=float, default=SLEEP, help="件ごとの待機秒")
    ap.add_argument("--deploy", action="store_true", default=None, help="取得後に必ずデプロイ")
    ap.add_argument("--no-deploy", action="store_true", help="デプロイしない（ローカルのみ）")
    ap.add_argument("--project", default="tweet-archive", help="Pages プロジェクト名")
    args = ap.parse_args()
    # デフォルト: wrangler が使えるなら自動デプロイ、ダメならローカルのみ
    if args.no_deploy:
        do_deploy = False
    elif args.deploy:
        do_deploy = True
    else:
        do_deploy = wrangler_available()

    root = Path.cwd()
    urls_path = Path(args.urls)
    if not urls_path.is_absolute():
        urls_path = root / urls_path

    out = Path(args.out)
    if not out.is_absolute():
        out = root / out

    data_dir = out / "data"
    items_dir = data_dir / "items"
    images_dir = out / "images"
    data_dir.mkdir(parents=True, exist_ok=True)
    items_dir.mkdir(parents=True, exist_ok=True)
    if not args.no_media:
        images_dir.mkdir(parents=True, exist_ok=True)

    (out / "index.html").write_text(VIEWER_HTML, encoding="utf-8")

    ids = load_ids(urls_path)
    print(f"対象: {len(ids)} 件")
    if not ids:
        print("URLがありません。")
        sys.exit(1)

    bookmarks_path = data_dir / "bookmarks.json"
    existing: dict[str, dict[str, Any]] = {}
    if bookmarks_path.exists():
        try:
            for row in json.loads(bookmarks_path.read_text(encoding="utf-8")):
                existing[str(row["id"])] = row
        except (json.JSONDecodeError, KeyError, TypeError):
            pass

    ok = fail = 0
    for i, tid in enumerate(ids, 1):
        print(f"[{i}/{len(ids)}] {tid}")
        tweet = fetch_one(tid)
        if not tweet:
            fail += 1
            time.sleep(args.sleep)
            continue

        media = collect_media(tweet)
        source_urls = [m["url"] for m in media]
        local_paths = save_media(tid, media, images_dir, download=not args.no_media)
        item = normalize(tweet, tid, local_paths, source_urls)
        (items_dir / f"{tid}.json").write_text(
            json.dumps(item, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        existing[tid] = item
        ok += 1
        time.sleep(args.sleep)

    bookmarks = list(existing.values())
    bookmarks.sort(
        key=lambda x: int(x["id"]) if str(x.get("id", "")).isdigit() else 0,
        reverse=True,
    )
    bookmarks_path.write_text(
        json.dumps(bookmarks, ensure_ascii=False, indent=2), encoding="utf-8"
    )

    print()
    print(f"完了: 成功 {ok} / 失敗 {fail}")
    print(f"出力: {out.resolve()}")
    if fail:
        print("※ 失敗分は削除済み・鍵垢・API側で見えない投稿の可能性があります")

    if do_deploy:
        print()
        print("デプロイ判定: 自動（不要なら --no-deploy）")
        code = deploy_pages(out, args.project)
        if code == 2:
            print("取得までは完了しています。ブラウザで login を完了してから再実行:")
            print("  python tweet_archive.py")
        elif code != 0:
            print("デプロイ失敗。取得結果は archive に残っています。")
            sys.exit(code)
        else:
            print("デプロイ完了")
    else:
        print()
        print("ローカルのみ（デプロイなし）")
        print("確認:  python -m http.server 8080 -d archive")
        print("公開:  python tweet_archive.py --deploy")


if __name__ == "__main__":
    main()
