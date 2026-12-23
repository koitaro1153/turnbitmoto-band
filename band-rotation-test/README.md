# 回転テスト

Xiaomi Smart Band 10 向けの Vela JS アプリです。パッケージは `dev.turnbitmoto.rotationtest` です。起動時は縦表示です。タップで方式が進み、最後の次は方式 0 に戻ります。どの方式でも長押しでアプリを終了できます。

| 方式 | 描画 |
| --- | --- |
| 0 | 縦の初期画面 |
| 1 | 520 × 212 のコンテナーを中心で 90° 回転し、`left` / `top` で配置 |
| 2 | 同じコンテナーを左上で 90° 回転し、`translateX` で配置 |
| 3 | 212 × 520 の Canvas 2D に `translate` / `rotate` を適用し、文字と線を描画 |
| 4 | 各要素の左上座標を縦画面へ変換し、各要素を個別に 90° 回転 |
| 5 | あらかじめ 90° 回転した PNG を標準の `image` で表示 |
| 6 | 左上で 90° 回転し、`left: 212px` で配置する案内アプリと同じ変形 |

下端の方式ラベルとタップ・長押しの入力面は縦のままです。横向きの矢印、距離、時刻、残り時間、四隅の色付きの印を確認します。ログの `[rotation-test]` には選択した方式、Canvas の実行結果、PNG の読み込み結果、終了要求が残ります。CSS の表示結果は画面の印で判定します。Canvas 2D を提供しないランタイムでは方式 3 に「Canvas 描画不可」と表示します。

## ビルド

Node.js 18 以上と Vela SDK を用意し、`band-rotation-test/` で `npm ci` と `npm run build` を実行します。既存の証明書で署名するときは、プロジェクトをリポジトリ外の専用ディレクトリにコピーし、そこで `sign/debug/` に鍵と証明書を置いてビルドします。詳細は案内アプリの手順を参照してください。 [RPK のビルド手順](../band/README.md#rpk-をビルドする)

AIoT-IDE では `xiaomi10Band` を選び、エミュレータで RPK を開きます。 [Vela の画面サイズ設定](https://iot.mi.com/vela/quickapp/en/tools/debug/multi-screens.html)
