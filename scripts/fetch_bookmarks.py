#!/usr/bin/env python3
"""
ツイートURL一覧から本文・画像を取得し、静的アーカイブを生成する。

使い方:
  1. プロジェクト直下の urls.txt に 1行1URL で書く
  2. python scripts/fetch_bookmarks.py
  3. archive/ を Cloudflare Pages または R2 にアップロード

依存: pip install -r requirements.txt
"""

from __future__ import annotations

import json
import re
import sys
import time
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import requests

# ===== 設定 =====
ROOT = Path(__file__).resolve().parent.parent
URLS_FILE = ROOT / "urls.txt"
ARCHIVE_DIR = ROOT / "archive"
DATA_DIR = ARCHIVE_DIR / "data"
ITEMS_DIR = DATA_DIR / "items"
IMAGES_DIR = ARCHIVE_DIR / "images"
BOOKMARKS_JSON = DATA_DIR / "bookmarks.json"

# 取得元（認証不要・公開ツイート向け）
FX_API = "https://api.fxtwitter.com/status/{id}"

REQUEST_TIMEOUT = 30
SLEEP_BETWEEN = 0.8  # レート緩和（秒）
USER_AGENT = "tweet-archive-fetcher/1.0"


def extract_tweet_id(url: str) -> str | None:
    """x.com / twitter.com / fxtwitter などのURLから status ID を取り出す。"""
    url = url.strip()
    if not url or url.startswith("#"):
        return None
    m = re.search(r"/status/(\d+)", url)
    if m:
        return m.group(1)
    # 数字だけの行も許可
    if re.fullmatch(r"\d+", url):
        return url
    return None


def fetch_tweet(tweet_id: str) -> dict[str, Any] | None:
    """FxTwitter API から1件取得。"""
    url = FX_API.format(id=tweet_id)
    try:
        r = requests.get(
            url,
            timeout=REQUEST_TIMEOUT,
            headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
        )
        if r.status_code != 200:
            print(f"  [!] HTTP {r.status_code}: {tweet_id}")
            return None
        data = r.json()
        # 新旧フォーマット両対応
        tweet = data.get("tweet") or data.get("status") or data
        if not isinstance(tweet, dict):
            print(f"  [!] 予期しないJSON: {tweet_id}")
            return None
        if data.get("code") not in (None, 200) and not tweet.get("text") and not tweet.get("id"):
            print(f"  [!] 取得失敗 code={data.get('code')}: {tweet_id}")
            return None
        return tweet
    except requests.RequestException as e:
        print(f"  [!] 通信エラー {tweet_id}: {e}")
        return None


def collect_media_urls(tweet: dict[str, Any]) -> list[dict[str, str]]:
    """画像・動画サムネ等のURLを抽出。"""
    media_list: list[dict[str, str]] = []
    media = tweet.get("media") or {}
    # photos
    for p in media.get("photos") or []:
        u = p.get("url") or p.get("image")
        if u:
            media_list.append({"type": "photo", "url": u})
    # videos / gifs — 可能なら最高画質、なければ thumbnail
    for v in media.get("videos") or []:
        u = None
        variants = v.get("variants") or []
        # bitrate 付き mp4 を優先
        mp4s = [x for x in variants if "mp4" in str(x.get("content_type", "")) or str(x.get("url", "")).endswith(".mp4")]
        if mp4s:
            mp4s.sort(key=lambda x: x.get("bitrate") or 0, reverse=True)
            u = mp4s[0].get("url")
        if not u:
            u = v.get("url") or v.get("thumbnail_url")
        if u:
            media_list.append({"type": "video", "url": u})
    # フラットな all 配列がある場合
    for m in media.get("all") or []:
        u = m.get("url")
        if u and not any(x["url"] == u for x in media_list):
            media_list.append({"type": m.get("type") or "photo", "url": u})
    return media_list


def download_file(url: str, dest: Path) -> bool:
    if dest.exists() and dest.stat().st_size > 0:
        return True
    try:
        r = requests.get(
            url,
            timeout=REQUEST_TIMEOUT,
            headers={"User-Agent": USER_AGENT},
            stream=True,
        )
        if r.status_code != 200:
            print(f"  [!] 画像DL失敗 HTTP {r.status_code}: {url[:80]}")
            return False
        dest.parent.mkdir(parents=True, exist_ok=True)
        with open(dest, "wb") as f:
            for chunk in r.iter_content(chunk_size=64 * 1024):
                if chunk:
                    f.write(chunk)
        return True
    except requests.RequestException as e:
        print(f"  [!] 画像DLエラー: {e}")
        return False


def extension_from_url(url: str, default: str = ".jpg") -> str:
    path = urlparse(url).path
    suffix = Path(path).suffix.lower()
    if suffix in {".jpg", ".jpeg", ".png", ".webp", ".gif", ".mp4", ".mov"}:
        return suffix
    return default


def normalize_item(tweet: dict[str, Any], tweet_id: str, local_images: list[str]) -> dict[str, Any]:
    author = tweet.get("author") or {}
    text = tweet.get("text") or tweet.get("full_text") or ""
    return {
        "id": str(tweet.get("id") or tweet_id),
        "url": tweet.get("url") or f"https://x.com/i/status/{tweet_id}",
        "text": text,
        "date": tweet.get("created_at") or tweet.get("date") or "",
        "author": author.get("name") or tweet.get("author_name") or "",
        "handle": author.get("screen_name") or author.get("username") or "",
        "images": local_images,  # ローカル相対パス or 元URL
        "source_media": [m["url"] for m in collect_media_urls(tweet)],
    }


def load_url_list() -> list[str]:
    if not URLS_FILE.exists():
        print(f"urls.txt がありません: {URLS_FILE}")
        print("1行に1つ、ツイートURLを書いてください。")
        sys.exit(1)
    lines = URLS_FILE.read_text(encoding="utf-8").splitlines()
    ids: list[str] = []
    seen: set[str] = set()
    for line in lines:
        tid = extract_tweet_id(line)
        if tid and tid not in seen:
            seen.add(tid)
            ids.append(tid)
    return ids


def main() -> None:
    download_images = True
    if "--no-images" in sys.argv:
        download_images = False

    DATA_DIR.mkdir(parents=True, exist_ok=True)
    ITEMS_DIR.mkdir(parents=True, exist_ok=True)
    if download_images:
        IMAGES_DIR.mkdir(parents=True, exist_ok=True)

    tweet_ids = load_url_list()
    print(f"対象: {len(tweet_ids)} 件")

    # 既存 bookmarks を読んでマージ（再実行で追加・更新）
    existing: dict[str, dict[str, Any]] = {}
    if BOOKMARKS_JSON.exists():
        try:
            for row in json.loads(BOOKMARKS_JSON.read_text(encoding="utf-8")):
                existing[str(row["id"])] = row
        except (json.JSONDecodeError, KeyError):
            pass

    ok = 0
    fail = 0
    for i, tid in enumerate(tweet_ids, 1):
        print(f"[{i}/{len(tweet_ids)}] {tid}")
        tweet = fetch_tweet(tid)
        if not tweet:
            fail += 1
            time.sleep(SLEEP_BETWEEN)
            continue

        media = collect_media_urls(tweet)
        local_images: list[str] = []

        if download_images and media:
            for idx, m in enumerate(media):
                ext = extension_from_url(m["url"], ".mp4" if m["type"] == "video" else ".jpg")
                name = f"{tid}_{idx}{ext}"
                dest = IMAGES_DIR / name
                if download_file(m["url"], dest):
                    local_images.append(f"images/{name}")
                else:
                    # DL失敗時は元URLを残す
                    local_images.append(m["url"])
        else:
            local_images = [m["url"] for m in media]

        item = normalize_item(tweet, tid, local_images)
        (ITEMS_DIR / f"{tid}.json").write_text(
            json.dumps(item, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        existing[tid] = item
        ok += 1
        time.sleep(SLEEP_BETWEEN)

    # 一覧は新しい順（urls.txt の後ろが新しい想定なら reverse してもよい）
    bookmarks = list(existing.values())
    # id の大きい順（だいたい新しい）
    bookmarks.sort(key=lambda x: int(x["id"]) if str(x["id"]).isdigit() else 0, reverse=True)

    BOOKMARKS_JSON.write_text(
        json.dumps(bookmarks, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    print()
    print(f"完了: 成功 {ok} / 失敗 {fail}")
    print(f"一覧: {BOOKMARKS_JSON}")
    print(f"詳細: {ITEMS_DIR}")
    if download_images:
        print(f"画像: {IMAGES_DIR}")
    print()
    print("次: archive/ フォルダを Cloudflare Pages にデプロイするか、R2 にアップロードしてください。")


if __name__ == "__main__":
    main()
