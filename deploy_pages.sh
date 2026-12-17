#!/usr/bin/env bash
# Cloudflare Pages に archive/ を1コマンドでデプロイ（Mac/Linux）
# 初回だけ: npm i -g wrangler  と  wrangler login
#
# 使い方:
#   ./deploy_pages.sh
#   ./deploy_pages.sh my-tweet-archive

set -e
PROJECT="${1:-tweet-archive}"
DIR="${2:-archive}"

if [ ! -d "$DIR" ]; then
  echo "フォルダがありません: $DIR"
  echo "先に python tweet_archive.py を実行してください"
  exit 1
fi

echo "Deploy: $DIR -> Pages project '$PROJECT'"
npx --yes wrangler pages deploy "$DIR" --project-name "$PROJECT"
