# 仕様: 横向きの案内のアプリが実機で真っ黒になる原因を探す「案内テスト」

2026-12-24 決定。仕様は Claude Code、実装は Codex。

## 分かっていること
- 横向きの案内のアプリ（`8673ac9`、`dev.turnbitmoto.band`）を Band 10 に入れて開くと、**充電中以外は画面がつかなくなった**（真っ黒）。アプリを消して直った。
- 回転テスト（`dev.turnbitmoto.rotationtest`）では、**案内のアプリと同じ回し方（方式 6）を含め、CSS の回転は実機で全部出た**（canvas だけ使えない）。→ **原因は回し方ではない。**
- 縦向きの BandProbe 用のアプリ（`TurnBitMoto-band-probe-0.1.0.rpk`）は実機で問題なかった（点灯の要求・送受信も OK）。
- 案内のアプリにだけあるもの: `setKeepScreenOn` を開いた直後から呼ぶ作り、変換した矢印の PNG 約 100 枚、回す向きを `storage` に覚える、長押しで向きを切り替える、横向きの画面と流れる道の名前（タイマー）、iPhone との接続（`interconnect`）。

## 作るもの

### 1. バンドのアプリ「案内テスト」（`band-guidance-test/`）
- パッケージ名 **`dev.turnbitmoto.guidetest`**、表示名「案内テスト」。案内のアプリと別なので、消しても影響しない。
- 中身は案内のアプリ（`band/`、横向きの版）と同じ画面・処理を使う（写すか、共通の部分を読み込む）。そのうえで:
- **開いた直後は縦のまま**、「案内テスト」「タップで次の段へ / 長押しで終了」と、段の一覧を出す。
- **タップするたびに 1 段ずつ機能を足す。** 各段で、画面の下の端（回さない）に「段 N: 名前 OK / エラー（中身）」を出す。どの段でも **タップと長押しは必ず効く**（`try/catch` で包み、エラーでも止まらない）。
  1. 横向きの画面を、見本の値（固定）で出す（矢印は自作の 11 枚）
  2. 回す向きを `storage` から読む・書く
  3. 変換した矢印の PNG を使う（ある場合だけ。ないときは「なし」と出す）
  4. 流れる道の名前（タイマー）を動かす
  5. `interconnect` で iPhone とつながる（BandProbe から案内の見本を受けて描く・`ack` を返す）
  6. `setKeepScreenOn(true)` を呼ぶ（結果を出す）
  7. `setKeepScreenOn(false)` を呼ぶ（結果を出す）
- 各段の結果は `console` にも出す。
- 段ごとに何をしたか分かるよう、**画面の隅に小さく「段 N」を常に出す**（回した絵が見えなくても分かるように、回さずに）。

### 2. BandProbe（iPhone）
- 段 4（アプリとつなぐ）で、つなぐ相手を選べるようにする: **「TurnBitMoto」（`dev.turnbitmoto.band`）/「案内テスト」（`dev.turnbitmoto.guidetest`）**。初期値は今のまま TurnBitMoto。パッケージの指紋の扱い（初回に覚える）は相手ごとに分ける。
- 段 8 の見本は、どちらの相手にも送れる。

### 3. 確かめること
- エミュレータで、段 0〜7 を順に進めた画面を画像にする（`~/projects/ext/tbm-mock/band/design/guidetest-*.png`）。
- JavaScript のテスト、Linux の Swift のテスト、`scripts/test-band-probe.sh` を通す。
- RPK はいつもの鍵（`~/projects/ext/tbm-mock/band/sign/`）で署名して `~/projects/ext/tbm-mock/band/` に置く（変換した矢印を入れた版）。リポジトリには入れない。
- `band/`（案内のアプリ）は変えない。

## 守ること
- 公開リポジトリなので、鍵・個人の情報・位置の座標・Google の絵を入れない（変換した矢印は今までどおり `.gitignore`）。
- 小さくコミットする（`git -c user.name=koitaro1153 -c user.email=151452490+koitaro1153@users.noreply.github.com commit`、最後に `Co-Authored-By: Codex <noreply@openai.com>`）。**プッシュしない。**
- 報告に、真っ黒の原因の見立て（コードを読んで怪しい所）も書く。
