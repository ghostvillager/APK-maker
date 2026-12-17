# Cloudflare Pages に archive/ を1コマンドでデプロイ（Windows）
# 初回だけ: npm i -g wrangler  と  wrangler login
#
# 使い方:
#   .\deploy_pages.ps1
#   .\deploy_pages.ps1 -Project my-tweet-archive

param(
    [string]$Project = "tweet-archive",
    [string]$Dir = "archive"
)

if (-not (Test-Path $Dir)) {
    Write-Host "フォルダがありません: $Dir"
    Write-Host "先に python tweet_archive.py を実行してください"
    exit 1
}

Write-Host "Deploy: $Dir -> Pages project '$Project'"
npx --yes wrangler pages deploy $Dir --project-name $Project
