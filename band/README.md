# TurnBitMoto for Xiaomi Smart Band

Vela アプリのパッケージ名は `dev.turnbitmoto.band`。Xiaomi Smart Band 10 を対象とする試作です。

## RPK をビルドする

Node.js 18 以上と npm を用意します。AIoT-toolkit は初回起動時にローカルの Vela SDK ディレクトリを使います。署名はパッケージを更新する際も同じものを使います。鍵と証明書はリポジトリ外のアクセス制限されたディレクトリに保管します。

リポジトリの `band/` で JavaScript のテストを実行できます。

```sh
npm ci
npm test
```

自作の署名でパッケージ化する場合は、**リポジトリ外**の作業用ディレクトリで `aiot build` を実行します。ツールキットはビルド中にプロジェクトの一時コピーを親ディレクトリに作るため、次のように親ディレクトリごと分けます。例の `TURNBITMOTO_SIGN_DIR` は `private.pem` と `certificate.pem` を保存したディレクトリの絶対パスに設定します。

```sh
umask 077
band_build_root=$(mktemp -d)
mkdir -p "$band_build_root/project/sign/debug"
cp -R src package.json package-lock.json "$band_build_root/project/"
cp "$TURNBITMOTO_SIGN_DIR/private.pem" "$TURNBITMOTO_SIGN_DIR/certificate.pem" \
  "$band_build_root/project/sign/debug/"
cd "$band_build_root/project"
npm ci
npm run build
unzip -tq dist/dev.turnbitmoto.band.debug.0.1.0.rpk
```

現行のツールキットは署名ファイルの場所を表示します。出力で作業用ディレクトリの `sign/debug` が選ばれたことを確認します。長期利用する鍵の保管先には作業ディレクトリを使わないでください。

Display 用のビットマップを使うローカルビルドでは、上記のコピーを作る前に Python 3 と Pillow を用意し、`python3 tools/make-icons.py /path/to/ManeuverIconBitmaps.h` を実行します。引数を省くと隣の `turnbitmoto-android-gsi` の既定パスを読みます。変換先は Git の対象外の `src/common/maneuver/` です。変換素材がない場合は同梱の自作アイコンを使用します。

## AstroBox で Xiaomi Smart Band 10 に入れる

1. iOS 26.1 以上の iPhone に AstroBox を用意し、署名済みの試験用 RPK を「ファイル」から選べる場所に置きます。
2. AstroBox の設定で、Mi Fitness でバンドに使っているご自身の Xiaomi アカウントにログインします。機器を同期し、機器一覧で Xiaomi Smart Band 10 を選んで接続します。
3. AstroBox の「＋」からローカルの `.rpk` を選び、接続中の Band 10 に転送します。インストールが完了したら、バンドのアプリ一覧で「TurnBitMoto」を開きます。
4. BandProbe で認証まで進め、段 4 で「アプリとつなぐ」を実行します。

RPK を更新するときは、初回と同じ鍵と証明書を使います。署名が変わる場合は、バンド上のアプリを入れ直し、BandProbe で AuthKey を再登録します。

[AstroBox のインストールガイド](https://abox.run/docs/usage/install) · [AstroBox 公式サイト](https://astrobox.online/en/)

## エミュレータで表示する

AIoT-IDE のデバイス管理で、バンドの縦長サイズ（`xiaomi10Band`）のエミュレータを作ります。実行先としてそのエミュレータを選び、Debug で起動します。CLI は `npx aiot initEmulatorEnv` で SDK を準備し、`npm run emulator`（`aiot start`）で起動します。既定の機種でバンドのサイズを選べない場合は、AIoT-IDE で `xiaomi10Band` を選び直します。

待機画面には横向きに時計が表示されます。画面を長押しすると回転方向が切り替わり、アプリを開き直しても選択が残ります。案内画面を確認するときは、エミュレータ専用のコピーで下記の架空 JSON を `receive` に渡します。`npm test` でも同じ受信経路を模擬し、画面更新後の ack と常時点灯の解除を確認します。

## 案内の JSON v1

```json
{"v":1,"seq":123,"s":"g","m":5,"d":350,"r":"市道中央公園東口広場文化会館前通り","rt":540,"rd":4200,"eta":"12:46","nm":7,"nd":500,"p":350}
```

- `seq` は 0〜65535 で周回します。受信した連番を `{"ack":123}` で画面更新の直後に返します。
- `s` は案内中 `g`、再検索中 `r`、到着 `a`、案内なし `i`。iPhone の GPS ロストは `r` として案内を保留します。
- `m` は iPhone の Google maneuver 番号、`d` と `rd` はメートル、`rt` は秒、`eta` は iPhone の現地時刻です。
- `nm` は次の曲がりの番号、`nd` はそこまでの距離（m）です。任意の組で、揃っているときに小さい矢印と距離が表示されます。
- `p` は任意の進捗で、案内開始時の残り距離に対して進んだ割合を 0〜1000‰ で送ります。
- `r` は道路名の先頭 40 文字までです。UTF-8 の JSON が 200 バイトを超える場合は、末尾の文字を削って収めます。

## iPhone と組み合わせる

iPhone の設定で「バンドに案内を出す」をオンにします。手元の AuthKey は 32 桁の16進文字列を貼り付けるか、その文字列だけを含む UTF-8 のテキストファイルを「ファイル」から選びます。鍵は iPhone の Keychain に保管されます。Mi Fitness を終了し、バンドで TurnBitMoto を手動で開きます。

iPhone は認証後の RPK から最初に受け取った署名の指紋を記憶します。自分で換えた署名の RPK と再び組み合わせるときは、確認のうえで AuthKey を再登録します。バンドの検索は既接続の候補と記憶済みの UUID を調べ、前面スキャンでは `Band 10` を含む広告名を使用します。

[Xiaomi の AIoT-toolkit ガイド](https://iot.mi.com/vela/quickapp/en/tools/toolkit/start.html) · [バンドのエミュレータを選ぶ手順](https://iot.mi.com/vela/quickapp/en/tools/debug/multi-screens.html)

## BandProbe で通信を試す

iPhone の BandProbe で AuthKey を登録し、段 1 から順に進めます。段 4 ではバンドで TurnBitMoto を開き、段 5 では架空の案内を 1 回送ります。BandProbe と TurnBitMoto は Keychain のサービス名・アカウント・保存形式を共用します。iOS の既定のアクセスグループはアプリごとに異なるため、BandProbe 側でも鍵を登録してください。

Mi Fitness でペアリング済みなら、BandProbe の段 0 で「Mi Fitness のフォルダを選ぶ」を押し、「このiPhone内」の「Mi Fitness」を選びます。機器名と鍵の末尾 4 文字を確認し、対象を 1 台タップするとその鍵が保存されます。「鍵をコピー」を選ぶと、確認後にこの iPhone のクリップボードへ 60 秒だけコピーできます。AstroBox の AuthKey 欄に貼るときに使います。

段 6 の番号つきメッセージ `{"v":1,"probe":65536}` を受けると、バンドは番号と受信件数を試験画面に出し、`{"ack":65536,"t":<バンドの時刻 ms>}` を返します。停止後は最大 3 秒だけ未応答の ack を待ちます。遅延は iPhone の単調時計で往復を測り、バンドの時計との時刻合わせは不要です。段 7 では `{"v":1,"keep":true}` または `false` を送り、点灯・解除の結果を表示します。

段 8 の左折・右折の見本では次の案内が表示されます。「長い道の名前」で道路名のスクロールを、「走ったつもり」で距離と進捗の変化を確認できます。

接続済み・記憶済みの候補は接続時に RSSI を読みます。ATT MTU は CoreBluetooth の応答なし書き込み上限に 3 バイトを加えた推定値です。計測記録は iPhone の「ファイル」アプリで BandProbe のフォルダから取り出せます。

Band 10 サイズの Vela エミュレータで、架空のプローブを 3 件と点灯要求を 1 件渡した画面です。エミュレータでは点灯 API が失敗を返しました。[試験画面](docs/bandprobe-emulator.png)
