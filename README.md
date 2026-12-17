# Tweet Archive（PC取得 → R2 / Pages 配信）

ツイートURLから本文と画像を取得し、静的ファイルとして保存します。  
`archive/` を Cloudflare Pages または R2 に置けば、Xのブックマークフォルダより安定して一覧できます。

## フォルダ構成（この名前のまま使う）

```
tweet-archive/
├── urls.txt                 … 取得するURL一覧（1行1URL）
├── requirements.txt
├── README.md
├── scripts/
│   └── fetch_bookmarks.py   … 取得スクリプト
└── archive/                 … これをそのまま Pages / R2 にアップロード
    ├── index.html           … 簡易ビューア
    ├── data/
    │   ├── bookmarks.json   … 一覧
    │   └── items/           … 1件ごとのJSON
    └── images/              … ダウンロードした画像
```

差し替え時は **同じフォルダ名のまま** 上書きしてください。

## 準備（PC）

```bash
cd tweet-archive
python -m venv .venv

# Windows
.venv\Scripts\activate
# macOS / Linux
source .venv/bin/activate

pip install -r requirements.txt
```

## 使い方

1. `urls.txt` にツイートURLを書く（1行1つ）

```
https://x.com/ユーザー名/status/1234567890
```

2. 取得を実行

```bash
python scripts/fetch_bookmarks.py
```

画像をダウンロードせずURLだけ残す場合:

```bash
python scripts/fetch_bookmarks.py --no-images
```

3. 生成物はすべて `archive/` 以下

## Cloudflare Pages に置く（簡単）

1. [Cloudflare Dashboard](https://dash.cloudflare.com/) → Workers & Pages → Create → Pages
2. 「Upload assets」で `archive` フォルダの中身をアップロード  
   （`index.html` と `data/` が同じ階層になるように）
3. 発行された `*.pages.dev` URLを開く

更新するときは、同じプロジェクトに再度アップロード（上書き）するだけです。

## Cloudflare R2 に置く場合

1. R2 バケットを作成し、公開アクセスを有効化（またはカスタムドメイン）
2. `archive/` 配下をアップロード（`index.html`, `data/`, `images/`）
3. 公開URLで `index.html` にアクセス

大量画像がある場合は、専用の同期ツール（rclone 等）が楽です。

```bash
# 例: rclone（要設定）
rclone sync ./archive my-r2:bucket-name
```

## VPS から速度測定（VPNなし）

別地域のVPSにSSHして:

```bash
curl -o /dev/null -s -w "DNS:%{time_namelookup} 接続:%{time_connect} TTFB:%{time_starttransfer} 合計:%{time_total}\n" \
  https://あなたのPagesのURL/data/bookmarks.json

curl -o /dev/null -s -w "サイズ:%{size_download} 合計:%{time_total}s\n" \
  https://あなたのPagesのURL/images/（画像ファイル名）
```

## 注意

- 公開ツイートのみ取得できます（鍵垢・削除済みは不可）
- 取得は第三者の公開API（api.fxtwitter.com）を利用します。将来仕様が変わる可能性があります
- 連続取得は間隔を空けていますが、件数が多いと時間がかかります
- 再実行すると既存IDは更新・マージされます

## 変更・差し替えするファイル

| 目的 | 触る場所 |
|------|----------|
| URL追加 | `urls.txt` |
| 再取得 | `scripts/fetch_bookmarks.py` を再実行 |
| 配信更新 | `archive/` 全体を Pages/R2 に上書き |
| 見た目 | `archive/index.html` |
