# 仕様: 公開リポジトリ turnbitmoto-band を作る（案 A）

2026-12-23 決定。仕様は Claude Code、実装は Codex。

## 目的

バンド（Xiaomi Smart Band 10）との通信の部品・BandProbe・バンドのアプリを、**公開リポジトリ `koitaro1153/turnbitmoto-band`** に移す。公開なので GitHub の CI（Mac を含む）が無料になる。TurnBitMoto（非公開のリポジトリ）は、あとでこのリポジトリを **Swift のパッケージとして読み込む**（今回は TurnBitMoto 側は変えない）。

ライセンス: **Apache-2.0**（自作の部分）。流用したコードの表示（BlueBand Map = Apache-2.0、Freeband = MIT）はそのまま残す。

## 元にするもの

TurnBitMoto（非公開）の試作のブランチ。過去の履歴は持ってこない（このリポジトリは新しい履歴で始める）。

## 作る形

```
turnbitmoto-band/
  Package.swift                 # ライブラリ TurnBitMotoBand（iOS 17 以上。テストは Linux でも動く部分だけ）
  Sources/TurnBitMotoBand/      # 元の TurnBitMoto/Band/ のうち、下の「移すもの」
  Tests/TurnBitMotoBandTests/   # 元の Tests/BandAuthenticatorTests・BandProtocolTests・BandGuidanceTests など
  BandProbe/                    # 元の BandProbe/（アプリ）。project.yml（XcodeGen）でパッケージを読み込む
  BandProbeTests/               # 元の BandProbeTests/
  band/                         # 元の band/（バンドの Vela アプリの元）。署名の鍵・dist・node_modules は入れない
  scripts/                      # test-band-probe.sh、package-band-probe-ipa.sh（このリポジトリ用に直す）
  .github/workflows/            # テストと BandProbe の IPA 作り（Mac、手で起動と main へのプッシュで動く）
  LICENSE                       # Apache-2.0 の本文
  THIRD_PARTY_NOTICES.md        # 流用元の表示（BlueBand Map・Freeband）
  README.md                     # 日本語。何のためのものか、BandProbe の使い方、バンドのアプリの入れ方
```

### 移すもの（`TurnBitMoto/Band/` から）
- 移す: `BlueBand/`（全部）、`BandBluetooth`、`BandSendQueue`、`BandKeychain`、`BandGuidance`、`MiFitnessKeyLoader`、`THIRD_PARTY_NOTICES.md`
- **移さない**（TurnBitMoto に残す）: `BandNavigationClient`（`NavigationFrame` を使う）、`BandSettingsSection`（TurnBitMoto の設定画面）
- パッケージにするので、TurnBitMoto と BandProbe から使う型・関数には `public` を付ける。**振る舞いは変えない。**
- `BandGuidance` を `NavigationFrame` から作る部分（今は TurnBitMoto の `NavigationModels.swift` にある）は TurnBitMoto に残る。そのために要る初期化は `public` にする。

### BandProbe
- 今の BandProbe と同じ画面・振る舞い。`TurnBitMoto/Band/` を直接読み込む代わりに、パッケージ `TurnBitMotoBand` を読み込む。
- bundle id は今のまま `dev.turnbitmoto.bandprobe`（入れ直さなくてよいように）。
- **今回いっしょに足す:** 段 0 の機器の一覧の画面に「**鍵をコピー**」のボタン（機器ごと）。押すと、その機器の鍵（32 文字の 16 進）を**クリップボードに 60 秒だけ、この iPhone だけに**置く（`UIPasteboard` の `expirationDate` と `localOnly`）。押す前に「鍵は人に見せない・送らない。60 秒で消えます」と確かめる。記録には「鍵をコピーした（機器の名前）」だけを出す。AstroBox の AuthKey 欄に貼るため。

### CI
- 公開リポジトリなので無料。`workflow_dispatch` と `main` へのプッシュで動く。
- 中身: Linux でのテスト（ubuntu の Swift でパッケージの計算の部分と BandProbe のテスト。SQLite の開発用ファイルを入れる）、Mac での BandProbe のビルドと署名なし IPA。IPA は成果物として残す（**IPA に鍵は入らないので公開でよい**）。
- Mac の bash は 3.2（空の配列に注意）。

## 守ること（公開するので特に）
- **鍵（AuthKey）・署名の鍵・API キー・個人の情報（名前・住所・位置の座標・機器の固有の値）を入れない。** テストの値はすべて架空。元のリポジトリの作業記録（`docs/worklog.md`）・受信ログ・走った場所のデータは持ってこない。
- 最後に、入れたファイル全部を調べ、緯度経度らしい数字・鍵らしい 32 文字の 16 進・`BEGIN ... PRIVATE KEY`・メールアドレスがないことを確かめ、結果を報告に書く。
- このリポジトリの中だけで作業する。git のコミットには指定の GitHub noreply の著者情報と Codex の共同著者情報を使う。
- **GitHub にリポジトリを作らない・プッシュしない。** 公開はクロくんが中身を確かめてから行う。
- このサーバーの Swift（`. ~/.local/share/swiftly/env.sh`、6.4.4）で、Linux で動くテストを通す。iPhone 専用の部分は CI で確かめる前提で丁寧に書き、確かめていないことは報告に書く。

## 次（今回はやらない）
- TurnBitMoto（非公開）を、`TurnBitMoto/Band/` の写しの代わりにこのパッケージを読み込む形にする（`project.yml` の `packages`）。
