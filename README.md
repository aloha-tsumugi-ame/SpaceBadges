# SpaceBadges

**Mission Control を開いた瞬間に、どの画面がどのアプリか分かります。**

上部の「操作スペース」バーを展開すると、フルスクリーンのサムネイルにアイコンと名前が並びます。1枚ずつポインタを合わせる必要はありません。

[**macOS 用 ZIP をダウンロード（v0.4.5）**](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.4.5/SpaceBadges-v0.4.5-macOS-universal.zip) · [リリース情報](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/tag/v0.4.5) · [SHA-256](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.4.5/SpaceBadges-v0.4.5-macOS-universal.zip.sha256)

A macOS menu bar app that labels full-screen Spaces and Split View pairs across displays in Mission Control. [English quick start](docs/English.md)

![通常のデスクトップには何も重ねず、フルスクリーンには1つ、Split Viewには左右2つのバッジを表示する例](docs/preview.png)

*合成イメージ。架空のアプリと本体の描画処理を使っています。*

## ZIP で使う

起動すると、画面右上の時計の近くに **SpaceBadges** と表示されます。ここをクリックするとメニューが開きます。見つからない場合は、Finder で起動中の `SpaceBadges.app` をもう一度開くと、ポインタの位置にメニューが出ます。

1. 上の ZIP を展開し、**SpaceBadges** フォルダを今後も使う場所に移します。
2. フォルダ内の **SpaceBadges.app** を開きます。Xcode やターミナルは不要です。
3. メニューバーに **SpaceBadges 許可待ち** が出たら、**システム設定 → プライバシーとセキュリティ → アクセシビリティ** で、そのアプリを追加してオンにします。**SpaceBadges → 許可を再確認** を選びます。
4. アプリをフルスクリーンにして Control ＋ ↑ を押し、上部のサムネイルを展開します。

> **プレビュー版** · macOS 13 以上を対象とした Universal アプリです。Apple Silicon の macOS 26.5.1 で開発しています。Intel Mac での実行は未確認です。
>
> アドホック署名で、Developer ID 署名と Apple の公証はありません。macOS や組織の設定で起動が制限される場合があります。業務用 Mac では組織の管理ルールに従ってください。[Apple の案内](https://support.apple.com/ja-jp/102445)

## ディスプレイと表示の設定

v0.4.5 では、表示指示が続くバッジが macOS の表示中一覧から2回連続で消えた場合、そのパネルを1回だけ作り直します。3画面環境で開閉時だけバッジが見える現象への対策です。修正後の実機確認は残っています。

**SpaceBadges** を開くと先頭にバージョンと接続画面数が出ます。画面数に2台までという制限はありません。複数のディスプレイを接続すると、各画面の上部に展開されたサムネイルを自動で調べます。表示先を選ぶ操作は不要です。片方の一覧が閉じたり折り畳まれたりすると、その画面のバッジだけが消えます。画面の配置や倍率が変わると配置を計算し直します。

**SpaceBadges → バッジの設定** で次の項目を変更できます。設定はこの Mac に保存されます。

| 項目 | 選択肢 | 初期値 |
| --- | --- | --- |
| 表示形式 | アイコンと名前、アイコンのみ、名前のみ | アイコンと名前 |
| サイズ | 小、標準、大 | 標準 |
| 背景の濃さ | 60%、85%、100% | 85% |
| 同じアプリのときだけウインドウ名を表示 | オン、オフ | オフ |
| 初期値に戻す | 表示設定だけをリセット | — |

![表示例。アイコンのみ、短いタイトルで区別した2枚のNami、名前だけのSplit View](docs/styles.png)

*複数の設定を並べた合成図。設定は全画面に共通です。*

タイトルをオンにすると、同一アプリが複数あり、個々のウインドウとの対応まで確認できた場合に短いタイトルを加えます。対応が曖昧なとき、アイコンのみのとき、狭いとき、分割タイルにはタイトルを出しません。画面共有中は文書名などが相手に見えることがあるため、必要に応じてオフにしてください。

## ソースからビルドする場合

Swift 5.9 以上と macOS SDK が必要です。Xcode または [Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/) を使用します。ビルド対象は macOS 13 以上です。外部パッケージはありません。

```sh
git clone https://github.com/aloha-tsumugi-ame/SpaceBadges.git
cd SpaceBadges
swift test
bash scripts/build.sh
bash scripts/run.sh
```

テストが失敗0件で終わり、ビルド時に署名を検証した `dist/SpaceBadges.app` ができます。起動するとメニューバーに **SpaceBadges** または **SpaceBadges 許可待ち** が現れます。Dock にはアイコンが出ません。次回からは同じフォルダで `bash scripts/run.sh` だけを実行します。

### 「SpaceBadges 許可待ち」が出たら

**「許可待ち」はアクセシビリティの許可が必要という意味です。** SpaceBadges は上部タイルの位置とアプリ名を読み取るためにこの権限を使います。

1. メニューバーの **SpaceBadges 許可待ち → 許可を案内（初回のみ）** を選びます。メニューが見つからない場合は、起動中の `SpaceBadges.app` を Finder でもう一度開きます。
2. **システム設定 → プライバシーとセキュリティ → アクセシビリティ** で **SpaceBadges** をオンにします。ターミナルへの許可は不要です。
3. **SpaceBadges → 許可を再確認** を選びます。ソースからビルドした場合は次のコマンドでも確認できます。

```sh
bash scripts/run.sh --check
```

`gui=true` と `trusted=true` が表示されたら準備完了です。通常の画面では `probe=idle matched=0` が正常です。

<details>
<summary>オンにしたのに trusted=false のままの場合</summary>

設定でオンに見えても、更新前のアプリに対する登録が残っていることがあります。同じパス、同じアプリ名でも、アドホック署名の条件はビルドによって変わります。まず「許可を再確認」を選び、許可済みならそのまま使えます。

v0.4.3 以降では **SpaceBadges → オンでも未許可のとき… → Finderで表示** で、実際に起動しているアプリを選択できます。この案内は何度でも開けます。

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
| 狭いタイル | 「アイコンと名前」ではアイコンだけに縮小。選んだ形式が安全に収まらなければ非表示 |
| 通常のデスクトップ、デスクトップ上の左右整列、中央のウインドウ、追加ボタン | 非表示 |
| 片側が不明、候補が複数、照合結果が矛盾 | 誤表示を避けるため非表示 |

**SpaceBadges → 一時停止** で表示と観測を止め、**有効にする** で再開します。`SpaceBadges 一時停止` は一時停止中、`SpaceBadges 診断中` は30秒診断中です。

## 仕組みとプライバシー

- [Accessibility API](https://developer.apple.com/documentation/applicationservices/axuielement_h) で上部の列とタイルの矩形を確認し、実行中のアプリ名や関連する全画面ウインドウと照合します。実アプリのアイコンをマウス操作が通過するパネルに描きます。
- 名前で判定できない場合、全画面ウインドウのタイトル全体をメモリ内で照合することがあります。ウインドウ名は初期状態では表示せず、設定や診断ファイルにも記録しません。
- v0.4.4 以降は、同じ画面で複数の全画面タイルに異なる作業名があり、通常の照合で識別できない場合、窓の位置・サイズ・所有元と候補アプリの「ウインドウ」メニューの項目名を照合します。メニューは操作せず、この方法で出すのはアプリ名とアイコンだけです。
- 本体はオフラインで動作します。v0.4.3 以降は、許可を確認したときの署名条件のハッシュを1件だけアプリの設定に保存し、更新後の復旧案内に使います。許可の有無はその都度 macOS に確認します。画面収録、入力監視、フルディスクアクセスは不要です。スクリーンショットや操作履歴を収集しません。
- 明示的に開始した実機診断だけが、最大30秒分の件数、相対時刻、矩形、匿名ID、判定理由などを `.local/` に書き出します。ZIP 版の保存先は展開した SpaceBadges フォルダと同じ階層にある `.local/` です。診断ファイルはモードごとに上書きします。生のアプリ名、ウインドウ名、URL は記録しません。

## 表示されないとき

- **SpaceBadges → 許可を再確認** を選びます。ソース版では `bash scripts/run.sh --check` も使えます。
- 上部のサムネイルを展開します。通常のデスクトップに2つの窓を並べただけの場合、上部はデスクトップ1枚です。
- **SpaceBadges → 全件と性能を診断（30秒）** を選び、Mission Control を開いてから閉じます。30秒後に **SpaceBadges → 画面ごとの診断結果** を開きます。たとえば3台を接続している場合、「同時に展開を検出　最大 3画面」なら、少なくとも1回は3画面の展開を同時に検出できています。画面番号は診断中だけの通し番号です。取得中断には一部のタイルを読み取れなかった回も含みます。表示指示の数は、実際に画面上で見えた数とは異なる場合があります。ソース版では `swift scripts/report.swift` で一致数、未判定数、Split View の検出件数などを確認できます。「診断開始（30秒）」は観測専用のため、その間のバッジ表示は止まります。

## 確認できた範囲と制約

- v0.4.3 で同じ画面に複数の全画面のターミナルを置いたとき、2枚とも表示されない報告があります。テスト用アプリでは、Mission Control の展開中に窓の一覧が正常終了しても空になる現象を確認しました。v0.4.4 の補完処理は日本語・英語の窓メニューに対応し、同名の窓、項目名の省略、所属が曖昧な場合には表示を見送ります。新しい照合処理で別アプリのメニューが読めるか、3画面の MacBook Pro で表示が回復するかは実機確認が残っています。[実機での確認方法](docs/Testing.md)

- 複数画面は主画面の左右・上下への配置、1倍と2倍の混在、片方だけの折り畳み・応答遅延、画面構成変更を合成テストで検証しました。v0.4.1 では、3画面のいずれかで取得に失敗する状況を合成データで90回試しました。複数の物理ディスプレイでの同時表示は未確認です。
- v0.3.0 で同じアプリを別々に全画面にしたときに2枚が未判定になったため、v0.4.0 では他のアプリが応答しない場合も期限内で照合を続けます。アプリ名や所有ウインドウを確定できないタイルには表示しません。
- 日本語環境の v0.3.0 では Split View の左右の名前・アイコンと順序を目視確認しています。macOS のバージョンや言語によって、上部の列や名前を取得できない場合があります。
- 待機時の観測間隔は約320 ms、展開中は約100 msです。

[不具合の報告](https://github.com/aloha-tsumugi-ame/SpaceBadges/issues) には macOS のバージョン、表示言語、画面数、再現手順、期待した件数と実際の件数を添えてください。個人情報を含む画面や診断ファイルの添付は不要です。

## 更新・終了・削除

**SpaceBadges → SpaceBadgesを終了** で終了できます。v0.4.0 以前のメニューは「SB」と表示されます。ZIP 版の更新は、終了後に新しい ZIP を展開し、アプリを入れ替えて許可を再確認します。ソース版の更新は次の順で実行します。

```sh
bash scripts/run.sh --stop
git pull --ff-only
swift test
bash scripts/build.sh
bash scripts/run.sh
bash scripts/run.sh --check
```

削除するときはアプリを終了し、アクセシビリティの一覧から SpaceBadges を外して、展開またはクローンしたフォルダを削除します。表示設定を消す場合は終了前に「バッジの設定 → 初期値に戻す」を選びます。初回案内の表示履歴も消す場合は、終了後に `defaults delete local.spacebadges.agent SpaceBadgesDidOfferPermission` を実行します。署名の比較履歴は同様に `defaults delete local.spacebadges.agent SpaceBadgesLastAllowedRequirement` で削除できます。ログイン項目は登録しません。

## 開発

[テストと実機診断の手順](docs/Testing.md) に、合成プレビューの作り方と2つのテストアプリを使った確認方法があります。上部タイルの調査には [ExtraMissionControls](https://github.com/seastwood/ExtraMissionControls) と [Hammerspoon の調査記録](https://github.com/Hammerspoon/hammerspoon/issues/3897) を参考にしました。

[MIT License](LICENSE) © 2026 aloha-tsumugi-ame
