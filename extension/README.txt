Tweet Archive Folders — Chrome 拡張

【入れ方】
1. Chrome で chrome://extensions を開く
2. 「デベロッパーモード」ON
3. 「パッケージ化されていない拡張機能を読み込む」
4. この extension フォルダを選択

【拡張ID】
ポップアップ上部に表示されます（chrome.runtime.id）。
外部アプリからメッセージを送る場合に使います。

【できること】
- フォルダ追加
- ツイートURL追加（今のタブから取得可）
- urls.txt / catalog.json をダウンロード
- 共有URL（Pages上の catalog.json）から読込

【共有の現実的な流れ（自作・安全）】
1. 拡張で編集 → catalog.json と urls.txt を保存
2. PCの C:\APK-maker\ に置く
3. python make_urls_txt.py --from-catalog catalog.json
   または urls.txt をそのまま使う
4. python folder_from_urls.py
5. python tweet_archive.py
   → Pages に公開（遠隔から閲覧）

「拡張から直接クラウドへ書く」は、書込用API（Cloudflare Worker等）が必要です。
writeUrl にそのエンドポイントを入れる想定です（未設定でもローカル編集+エクスポートは可）。

【アプリ側】
同じ catalog.json 形式を読めば、フォルダ・URL追加を共有できます。
WebViewアプリは Pages のURLを開くだけで閲覧可能です。
