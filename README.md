# Boundless Black 2 - Flutter 版

Python (Kivy) 版を参考に移植した Flutter クライアントです。

## 主な特徴

- **日本語IMEが普通に使える**（ネイティブ TextField を使用）
- PC側 bb2 への自動接続（UDPビーコン → 前回URL → LANスキャン）
- 捕獲チェックの双方向同期
- あいまい検索（ひらがな / カタカナ / ローマ字）
- 場所 → 方法 → ポケモン の階層ナビ

## 必要なもの

1. [Flutter SDK](https://docs.flutter.dev/get-started/install) をインストール
2. Android Studio または VS Code + Flutter 拡張
3. Android 端末 or エミュレータ

## 使い方

```bash
# 1. このフォルダに移動
cd bb2_flutter

# 2. 依存パッケージを取得
flutter pub get

# 3. 実機 or エミュレータで実行
flutter run

# 4. APK を作る（リリース用）
flutter build apk --release
```

生成された APK は以下にあります：

```
build/app/outputs/flutter-apk/app-release.apk
```

この APK をスマホにコピーしてインストールしてください。

## プロジェクト構成

```
bb2_flutter/
├── lib/
│   ├── main.dart              # エントリポイント
│   ├── models/models.dart     # Place / Method / Pokemon
│   ├── services/bb2_service.dart  # 接続・CSV・同期
│   ├── screens/home_screen.dart   # メイン画面
│   ├── widgets/
│   │   ├── place_tile.dart
│   │   └── pokemon_tile.dart
│   └── utils/search_normalize.dart  # あいまい検索
├── pubspec.yaml
└── README.md
```

## 注意

- PC側で bb2 サーバーが動いている必要があります
- 初回起動時は同じWi-Fiに接続してください
- 日本語フォントをカスタムしたい場合は `pubspec.yaml` の fonts 設定を有効化し、`assets/fonts/` に NotoSansJP などを置いてください

## Python版との違い

| 項目 | Kivy版 | Flutter版 |
|------|--------|-----------|
| 日本語IME | 問題あり（水色など） | 問題なし |
| UI | 自前描画 | Material 3 |
| ビルド | Buildozer | `flutter build apk` |
| 言語 | Python | Dart |
