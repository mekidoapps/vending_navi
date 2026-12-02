# 商品ジャンルのイラスト

`svg/` の10点は、自販機ナビのために独自に作図した飲料ジャンルの模式図です。メーカーのロゴ、商品名、外部の写真・素材・フォントは使用していません。販売商品の外観や在庫の確認には使いません。

公式分類は `lib/features/product_master/domain/entities/product_genre.dart` にあります。9種のファイル名はマスターIDと一致します。`other.svg` は「その他」、`unknown.svg` は欠落・未登録IDの共通表示です。

SVGを編集したら、リポジトリのルートで次を実行します。Python 3とFlutter SDK付属のDartを使います。

```sh
python3 tool/beverage_art/generate.py
python3 tool/beverage_art/generate.py --check
flutter test test/shared/widgets/beverage_art_test.dart
```

生成先は `lib/shared/widgets/beverage_art_data.dart` です。アプリはCustomPainterで描画し、SVG原本の同梱や外部通信は不要です。既存図形の形式は絶対座標のパス、楕円、角丸四角形、単色、回転です。
