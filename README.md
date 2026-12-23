# TurnBitMotoBand

Xiaomi Smart Band 10 に iPhone から案内を送るための Swift ライブラリ、通信試験用の iPhone アプリ BandProbe、バンドで案内を表示する Vela アプリです。

## Swift パッケージ

Xcode の「Add Package Dependencies」でこのリポジトリを追加し、プロダクト `TurnBitMotoBand` を iOS 17 以上のアプリにリンクしてください。Swift のファイルからは `import TurnBitMotoBand` で読み込めます。

## BandProbe を使う

Mac で Xcode 26 と XcodeGen を用意し、リポジトリのルートで次を実行します。

```sh
(cd BandProbe && xcodegen generate)
open BandProbe/BandProbe.xcodeproj
```

Xcode で署名チームと実機の iPhone を選び、BandProbe を実行します。Bundle ID は `dev.turnbitmoto.bandprobe` です。GitHub Actions の成果物にも署名なし IPA が含まれます。手元で IPA を生成する場合は `scripts/package-band-probe-ipa.sh` を実行します。IPA を実機に入れるには署名が必要です。

1. 段 0 で AuthKey を登録します。Mi Fitness でペアリング済みの場合は「Mi Fitness のフォルダを選ぶ」から「このiPhone内」の「Mi Fitness」を選び、機器名と鍵の末尾 4 桁を確認して対象をタップします。AuthKey が手元にある場合は「鍵を貼る」か「ファイルから読む」も使えます。
2. AstroBox の AuthKey 欄に貼る場合は、段 0 の機器一覧で対象の「鍵をコピー」を押し、確認画面で再度「鍵をコピー」を選びます。32 桁の16進文字列がこの iPhone のクリップボードに 60 秒だけ置かれます。記録にはコピーした機器名だけが残ります。鍵は人に見せたり送ったりしないでください。
3. 段 1 から順に、検索、接続、認証を進めます。段 4 でバンドのアプリ一覧から「TurnBitMoto」を開き、「アプリとつなぐ」を実行します。
4. 段 5 で架空の案内を 1 回送り、必要に応じて段 6 の連続送信、段 7 の点灯・解除を試します。計測記録は iPhone の「ファイル」アプリの BandProbe フォルダに保存されます。

## バンドに Vela アプリを入れる

1. Node.js 18 以上で Vela アプリをビルドし、署名済み RPK を作ります。署名の鍵をリポジトリの外に置いて作業する手順は [Vela アプリのビルド手順](band/README.md#rpk-をビルドする) を参照してください。
2. iPhone の「ファイル」から開ける場所に RPK を置きます。AstroBox で Xiaomi Smart Band 10 を選び、Mi Fitness と同じ Xiaomi アカウントから同期するか、段 0 でコピーした AuthKey を使って接続します。 [AstroBox のインストール](https://abox.run/docs/usage/install) · [機器の接続](https://abox.run/docs/usage/connection)
3. AstroBox でローカルの RPK を選んでバンドに転送します。バンドのアプリ一覧に「TurnBitMoto」が表示されたら開きます。 [AstroBox のインストール手順](https://abox.run/docs/usage/resource)

## テスト

Linux では Swift 6.4.4 と SQLite の開発用ファイル（Ubuntu では `libsqlite3-dev`）を用意します。リポジトリのルートでライブラリと BandProbe のロジックをテストできます。

```sh
scripts/test-band-probe.sh
(cd band && npm test)
```

Apple CommonCrypto を使うテストは Mac で実行します。GitHub Actions は `main` へのプッシュと手動起動で Linux と Mac の Swift テストを行い、Mac で `BandProbe-IPA` を成果物にします。

## ライセンス

自作部分は [Apache-2.0](LICENSE) です。BlueBand Map と Freeband の著作権表示およびライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) を参照してください。
