# テストと実機診断

[README に戻る](../README.md)

## 実画面を使わない確認

```sh
swift test
bash scripts/build.sh
bash scripts/run.sh --preview
open .local/preview.png
bash scripts/run.sh --control-test
bash scripts/run.sh --diagnostic-test
```

本体を起動済みならビルド行を省きます。プレビューとメニューの試験にはログイン中の GUI セッションが必要です。アクセシビリティの許可は不要です。

- 単体テストでは状態遷移、終了後の遅延応答、位置と倍率、並べ替え、同一アプリ、匿名化、Split View の左右の順序や片側欠落を確認します。
- プレビューは通常のデスクトップ1枚、全画面11枚、追加ボタンの合成図です。2枚目は拡大、7枚目は選択状態です。README の例は別の合成図です。
- `--control-test` は許可状態を模擬し、実際のメニュー操作を通して一時停止、再開、終了を確認します。成功時は `controls=pass quit=observed` と表示します。
- `--diagnostic-test` は約30秒間の合成入力を処理します。成功時は `replay=pass` と表示します。実機の診断ファイルは更新しません。

## 自作のテストアプリで確認する

通常の作業を中断できるときに実行します。テストアプリは紫の Badge A が2窓、オレンジの Badge B が1窓です。既存の作業用ウインドウを使う必要はありません。

```sh
bash scripts/run.sh
bash scripts/run.sh --check
bash scripts/fixtures.sh build
bash scripts/fixtures.sh verify
bash scripts/fixtures.sh start
```

1. `trusted=true` を確認します。Split View を試すには、Badge A の緑のボタンからフルスクリーンの左側分割を選び、右側に Badge B を指定します。
2. Mission Control 上部に2アプリが1枚のサムネイルとして現れることを確認します。ポインタを離しても、紫の A とオレンジの B が左右の順に同じバッジ内に表示されるか確認します。
3. タイルにポインタを合わせたときの追従、クリックでの切り替え、Esc での消去も確認します。通常のデスクトップと中央のウインドウにバッジが出ないことを確認します。
4. `bash scripts/fixtures.sh stop` で、この作業フォルダのテストアプリだけを終了します。

個別に全画面化する試験には、テストアプリを終了した状態で `bash scripts/fixtures.sh pair`（A・B 各1枚）または `bash scripts/fixtures.sh trio`（A 2枚・B 1枚）を実行します。画面が切り替わります。終了時は同じ `stop` を使います。

## 診断と読み方

| コマンド | 内容 |
| --- | --- |
| `bash scripts/run.sh --inspect` | その時点の匿名化済みの上部タイル情報を標準出力に表示。描画なし |
| `bash scripts/run.sh --read-only` | 読み取り専用の30秒診断 |
| `bash scripts/run.sh --single` | 非ホバーで異なる2アプリ以上を確認した後に仮バッジ1枚を表示 |
| `bash scripts/run.sh --all` | 全件を描画しながら30秒診断 |
| `swift scripts/report.swift` | 各モードの直近の集計を表示 |
| `swift scripts/panels.swift 10` | 本体のパネル数とアクティブ状態を10秒間観測。最大30秒 |
| `bash scripts/measure.sh` | 本体のCPU時間と常駐メモリを約1秒ごと、計61標本で集計 |

30秒診断はメニューからも開始できます。コマンドで開始する場合は常駐中の本体が再起動します。開始後に Mission Control を開き、上部を展開し、閉じます。終了後は通常の表示に戻ります。

集計の「一致」はタイルの枚数です。Split View は1枚として数えます。`splitPair` は両側の照合成功、`noIcon` はアイコン取得失敗、`unsafeLayout` は安全な配置を取れなかった状態です。`fixture1` と `fixture2` はテストアプリ A と B の対応数です。各最大値は別々の時刻のことがあります。

「表示指示」は描画を要求した件数です。画面上の名前・アイコンと左右の正しさは目視でも確認してください。表示・消去の時間は照会結果が確定してからメインスレッドで指示を出すまでの値です。観測間隔、照会時間、画面への反映時間は含みません。

## 動作中のビルドを残して更新する

```sh
bash scripts/build.sh --prepare
bash scripts/run.sh --stop
bash scripts/build.sh --prepared
bash scripts/run.sh
bash scripts/run.sh --check
```

最初のコマンドだけなら動作中のアプリを変更しません。切り替え時に直前のビルドを `.local/previous.zip` に退避します。必要なら終了後に `bash scripts/build.sh --restore` を実行して起動し直します。復元時にもアクセシビリティの許可を確認してください。

## 複数ディスプレイでの実機試験

1. ディスプレイを拡張表示で接続し、起動済みの本体で `bash scripts/run.sh --check` の `screens` が想定した台数かを確認します。ミラーリングで同じ映像が複製される状態は独立表示試験に含めません。
2. テスト用の A と B を別々のディスプレイで全画面にし、全件診断中に Mission Control を開きます。各画面で対応する上部タイルに収まること、片方だけ折り畳める環境では他方の表示が残ることを確認します。
3. `swift scripts/report.swift` で画面別の件数を確認します。画面番号は診断ごとに割り振った匿名番号です。各標本の `displays` と `rows` の `screen` で対応を追えます。実際のアプリとバッジが同じ画面にあるかは別途目視で確認します。
4. 設定で表示形式と濃さを変え、終了・再起動後も保持されることを確認します。ウインドウ名の表示はテスト窓でだけ試し、試験後は必要に応じて元に戻します。
5. 接続台数が変わったときに古い位置のパネルが消え、再展開時に正しい画面に表示されるか確認します。

## 配布用のビルド

`bash scripts/package.sh` は Apple Silicon と Intel 用の実行ファイルを個別にビルドし、Universal バイナリに統合します。ローカルのアドホック署名と展開後の照合を行い、`dist/releases/` に ZIP と SHA-256 ファイルを出力します。実行中のアプリやアクセシビリティの登録は変更しません。公開、Developer ID 署名、公証はこの手順に含みません。
