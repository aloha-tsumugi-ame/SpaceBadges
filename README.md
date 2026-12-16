# SpaceBadges

**Mission Control を開いた瞬間に、どの画面がどのアプリか分かります。**

上部の「操作スペース」バーを展開すると、フルスクリーンのサムネイルにアイコンと名前が並びます。1枚ずつポインタを合わせる必要はありません。

[**macOS 用 ZIP をダウンロード（v0.3.0）**](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.3.0/SpaceBadges-v0.3.0-macOS-universal.zip) · [リリース情報](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/tag/v0.3.0) · [SHA-256](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.3.0/SpaceBadges-v0.3.0-macOS-universal.zip.sha256)

A macOS menu bar app that labels full-screen Spaces and identified Split View pairs in Mission Control. [English quick start](docs/English.md)

![通常のデスクトップには何も重ねず、フルスクリーンには1つ、Split Viewには左右2つのバッジを表示する例](docs/preview.png)

*合成イメージ。架空のアプリと本体の描画処理を使っています。*

## ZIP で使う

1. 上の ZIP を展開し、**SpaceBadges** フォルダを今後も使う場所に移します。
2. フォルダ内の **SpaceBadges.app** を開きます。Xcode やターミナルは不要です。
3. メニューバーに **SB !** が出たら、**システム設定 → プライバシーとセキュリティ → アクセシビリティ** で、そのアプリを追加してオンにします。**SB → 許可を再確認** を選びます。
4. アプリをフルスクリーンにして Control ＋ ↑ を押し、上部のサムネイルを展開します。

> **プレビュー版** · macOS 13 以上を対象とした Universal アプリです。Apple Silicon の macOS 26.5.1 で動作確認しました。Intel Mac での実行は未確認です。
>
> アドホック署名で、Developer ID 署名と Apple の公証はありません。macOS や組織の設定で起動が制限される場合があります。業務用 Mac では組織の管理ルールに従ってください。[Apple の案内](https://support.apple.com/ja-jp/102445)

## ソースからビルドする場合

Swift 5.9 以上と macOS SDK が必要です。Xcode または [Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/) を使用します。ビルド対象は macOS 13 以上です。外部パッケージはありません。

```sh
git clone https://github.com/aloha-tsumugi-ame/SpaceBadges.git
cd SpaceBadges
swift test
bash scripts/build.sh
bash scripts/run.sh
```

テストが失敗0件で終わり、ビルド時に署名を検証した `dist/SpaceBadges.app` ができます。起動するとメニューバーに **SB** または **SB !** が現れます。Dock にはアイコンが出ません。次回からは同じフォルダで `bash scripts/run.sh` だけを実行します。

### 「SB !」が出たら

**「!」はアクセシビリティの許可待ちです。** SpaceBadges は上部タイルの位置とアプリ名を読み取るためにこの権限を使います。

1. メニューバーの **SB ! → 許可を案内（初回のみ）** を選びます。メニューが見つからない場合は、起動中の `SpaceBadges.app` を Finder でもう一度開きます。
2. **システム設定 → プライバシーとセキュリティ → アクセシビリティ** で **SpaceBadges** をオンにします。ターミナルへの許可は不要です。
3. **SB → 許可を再確認** を選びます。ソースからビルドした場合は次のコマンドでも確認できます。

```sh
bash scripts/run.sh --check
```

`gui=true` と `trusted=true` が表示されたら準備完了です。通常の画面では `probe=idle matched=0` が正常です。

<details>
<summary>オンにしたのに trusted=false のままの場合</summary>

ローカルのアドホック署名はビルドのたびに変わることがあります。特に更新後は、以前のビルドに対する許可が残っている可能性があります。

1. ZIP 版は Finder でアプリを選び、⌥⌘C でパスをコピーします。ソース版は次のコマンドでパスを表示してコピーします。

   ```sh
   printf '%s\n' "$PWD/dist/SpaceBadges.app"
   ```

2. アクセシビリティの一覧で SpaceBadges を選択し、下の「−」で古い登録を外します。
3. 「＋」を押し、⌘⇧G で先ほどのパスを貼り付けます。Return を押して「開く」を選び、オンにします。
4. 「許可を再確認」を選びます。必要なら一度終了し、同じアプリを再起動してください。

[Apple の許可手順](https://support.apple.com/ja-jp/guide/mac-help/mh43185/mac) · [コード署名とアプリの識別](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)

</details>

## 使い方

1. アプリをフルスクリーンにします。2つのアプリを1枚にまとめる場合は macOS の **Split View** を使います。
2. Control ＋ ↑ などで [Mission Control](https://support.apple.com/guide/mac-help/mh35798/mac) を開きます。上部が文字だけなら、ポインタを画面上端に移してサムネイルを展開します。
3. 目的の画面をクリックして切り替えます。Esc で閉じた場合もバッジは消えます。

| 画面の状態 | バッジ |
| --- | --- |
| フルスクリーン | 識別できた各タイルにアプリのアイコンと名前 |
| Split View | 左右の両方を識別できたとき、1つのタイルに2つのアイコンと名前 |
| 狭いタイル | 名前を省略。アイコンも収まらないときは非表示 |
| 通常のデスクトップ、デスクトップ上の左右整列、中央のウインドウ、追加ボタン | 非表示 |
| 片側が不明、候補が複数、照合結果が矛盾 | 誤表示を避けるため非表示 |

**SB → 一時停止** で表示と観測を止め、**有効にする** で再開します。`SB Ⅱ` は一時停止中、`SB ●` は30秒診断中です。

## 仕組みとプライバシー

- [Accessibility API](https://developer.apple.com/documentation/applicationservices/axuielement_h) で上部の列とタイルの矩形を確認し、実行中のアプリ名や関連する全画面ウインドウと照合します。実アプリのアイコンをマウス操作が通過するパネルに描きます。
- 名前で判定できない場合、全画面ウインドウのタイトル全体をメモリ内で照合することがあります。タイトルをバッジに表示したり、ファイルに記録したりしません。
- 本体はオフラインで動作します。画面収録、入力監視、フルディスクアクセスは不要です。スクリーンショットや操作履歴を収集しません。
- 明示的に開始した実機診断だけが、最大30秒分の件数、相対時刻、矩形、匿名ID、判定理由などを `.local/` に書き出します。ZIP 版の保存先は展開した SpaceBadges フォルダと同じ階層にある `.local/` です。診断ファイルはモードごとに上書きします。生のアプリ名、ウインドウ名、URL は記録しません。

## 表示されないとき

- **SB → 許可を再確認** を選びます。ソース版では `bash scripts/run.sh --check` も使えます。
- 上部のサムネイルを展開します。通常のデスクトップに2つの窓を並べただけの場合、上部はデスクトップ1枚です。
- **SB → 全件と性能を診断（30秒）** を選び、Mission Control を開いてから閉じます。30秒後にメニューで件数を確認します。ソース版では `swift scripts/report.swift` で一致数、未判定数、Split View の検出件数などを確認できます。「診断開始（30秒）」は観測専用のため、その間のバッジ表示は止まります。

## 確認できた範囲と制約

- 日本語環境の [v0.3.0](https://github.com/aloha-tsumugi-ame/SpaceBadges/tree/v0.3.0) で、Split View 1枚を含む対象8枚に同時にバッジを表示しました。分割した1枚は左右の名前・アイコンと順序を目視でも確認しました。すべての組み合わせでの正答率は未検証です。
- **同じアプリを別々の全画面で複数開いた場合**、そのアプリのバッジが出ないことがあります。テスト用の A を2枚、B を1枚開く試験では A の2枚が未判定になりました。Split View はこの条件でも検出できました。
- main では、一部のアプリが応答しなくても他のアプリの照会を続けるよう変更しました。上記の複数画面での改善は実機で再確認が必要です。
- 現在の対象は主画面です。macOS のバージョンや言語によって、上部の要素構成や表示名が変わる場合があります。待機時の観測間隔は約320 ms、展開中は約100 msです。

[不具合の報告](https://github.com/aloha-tsumugi-ame/SpaceBadges/issues) には macOS のバージョン、表示言語、画面数、再現手順、期待した件数と実際の件数を添えてください。個人情報を含む画面や診断ファイルの添付は不要です。

## 更新・終了・削除

**SB → SpaceBadgesを終了** で終了できます。ZIP 版の更新は、終了後に新しい ZIP を展開し、アプリを入れ替えて許可を再確認します。ソース版の更新は次の順で実行します。

```sh
bash scripts/run.sh --stop
git pull --ff-only
swift test
bash scripts/build.sh
bash scripts/run.sh
bash scripts/run.sh --check
```

削除するときはアプリを終了し、アクセシビリティの一覧から SpaceBadges を外して、展開またはクローンしたフォルダを削除します。初回案内の表示履歴も消す場合は、終了後に `defaults delete local.spacebadges.agent SpaceBadgesDidOfferPermission` を実行します。ログイン項目は登録しません。

## 開発

[テストと実機診断の手順](docs/Testing.md) に、合成プレビューの作り方と2つのテストアプリを使った確認方法があります。上部タイルの調査には [ExtraMissionControls](https://github.com/seastwood/ExtraMissionControls) と [Hammerspoon の調査記録](https://github.com/Hammerspoon/hammerspoon/issues/3897) を参考にしました。

[MIT License](LICENSE) © 2026 aloha-tsumugi-ame
