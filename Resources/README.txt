SpaceBadges   /   macOS 13+   /   Apple Silicon + Intel
https://github.com/aloha-tsumugi-ame/SpaceBadges

起動後、画面右上の時計の近くにある「SpaceBadges」をクリックするとメニューが開きます。
見つからない場合は Finder で起動中の SpaceBadges.app をもう一度開きます。

使い方
1. 以前の版を使っているときは、画面右上の「SpaceBadges」（v0.4.0以前は「SB」）から
   「SpaceBadgesを終了」を選びます。
   展開したフォルダを今後も使う場所に移して SpaceBadges.app を開きます。
2. 「SpaceBadges 許可待ち」はアクセシビリティの許可待ちです。「システム設定」→
   「プライバシーとセキュリティ」→「アクセシビリティ」で、今開いたアプリを
   追加してオンにし、「SpaceBadges」→「許可を再確認」を選びます。以前の版の許可が
   残っている場合は「オンでも未許可のとき…」→「Finderで表示」で起動中の
   アプリを確かめ、古い登録を「−」で外してから「＋」で追加し直します。
3. アプリをフルスクリーンにして Control ＋ ↑ を押します。Mission Control の
   上部が文字だけなら、ポインタを上端に移してサムネイルを展開します。
4. 「SpaceBadges」→「バッジの設定」で表示形式、サイズ、背景の濃さを変更できます。
   同一アプリのウインドウ名表示は初期状態でオフです。オンにすると、対応を
   確認できたときにタイトルの一部が画面に表示されます。画面共有時はご注意ください。

複数画面では「SpaceBadges」の先頭に接続画面数が出ます。表示が途切れるときは、
「全件と性能を診断（30秒）」を選び、Mission Control の上部を展開します。
30秒後に「SpaceBadges」→「画面ごとの診断結果」で、同時に検出した画面数を確認できます。
「同じ画面のウインドウ名で照合」は、複数の全画面ウインドウの位置と名前を
まとめて確認できた枚数です。タイルの所属やアプリが不明な場合は非表示です。
v0.4.5 では、表示指示が続いても表示一覧から消えたパネルを1回だけ作り直します。
「表示一覧に不在」と「再作成」の枚数を画面ごとに確認できます。
窓の一覧が空でも同じ画面に照合できる全画面タイルが2枚以上ある場合、
窓の位置・枚数と「ウインドウ」メニューの項目を照合します。メニューの操作はしません。
「窓メニューで補完」は、この経路で表示対象を追加できた観測回数です。
「一覧未完了と同時」は、未判定が出たときに一覧の取得も中断した回数です。
Split View では左右を両方特定したときに表示します。
同一アプリの複数タイルは、macOS が返す情報によっては識別できない場合があります。
許可を確認した版の署名条件のハッシュを1件だけアプリの設定に保存します。
本体はオフラインで動作し、画像やタイトルは保存しません。手動の30秒診断の集計元
データは、展開したフォルダと同じ階層の .local に匿名で保存します。
書き込めない場合は ~/Library/Application Support/SpaceBadges/ に保存します。

配布について
標準のプレビュー版はアドホック署名です。Developer ID 署名と Apple の公証はありません。
macOS や組織の管理設定で起動が制限されることがあります。組織の方針に従ってください。
https://support.apple.com/ja-jp/102445

English
Open SpaceBadges.app in the extracted folder. Click SpaceBadges near the clock.
Under System Settings → Privacy & Security
→ Accessibility, add the app and turn it on. Open Mission Control and expand the top
strip. Use SpaceBadges → バッジの設定 to change content, size and opacity. Showing short window
titles for repeated apps is optional and off by default. Take care when screen sharing.
This ad hoc signed preview has no Developer ID signature or notarization. macOS or
your organization may block it. Intel hardware is untested.
