# SpaceBadges for macOS

[日本語](../README.md) · [MIT license](../LICENSE)

SpaceBadges adds app icons and names to the expanded Spaces bar in Mission Control. You can scan the row without hovering over each thumbnail. A Split View Space gets one badge with both apps, provided both sides can be identified.

![Illustration of a desktop, full-screen apps and a Split View pair](preview.png)

*This illustration uses fictional apps and the actual badge renderer.*

## Quick start

[**Download the macOS universal ZIP (v0.4.6)**](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.4.6/SpaceBadges-v0.4.6-macOS-universal.zip) · [Release notes](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/tag/v0.4.6) · [SHA-256](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.4.6/SpaceBadges-v0.4.6-macOS-universal.zip.sha256)

Click **SpaceBadges** near the clock to open its menu. If it is hidden, reopen the running app in Finder to show its menu at the pointer. Older versions through v0.4.0 use **SB**.

1. Extract the ZIP, move the SpaceBadges folder to a permanent location and open **SpaceBadges.app**.
2. If **SpaceBadges 許可待ち** appears, go to **System Settings → Privacy & Security → Accessibility** and enable that copy of SpaceBadges. Choose **許可を再確認** in the SpaceBadges menu.
3. Open Mission Control with Control + ↑ and expand the top row. Choose **SpaceBadgesを終了** to quit.

This ad hoc signed preview targets macOS 13 or later. Intel hardware is untested. It has no Developer ID signature or Apple notarization. macOS or your organization may block it. [Apple's guidance](https://support.apple.com/102445)

## Build from source

The app was developed on macOS 26.5.1 on Apple Silicon with one display. The deployment target is macOS 13. Other macOS versions are unverified. Use Xcode or Command Line Tools with Swift 5.9 or later and the macOS SDK.

```sh
git clone https://github.com/aloha-tsumugi-ame/SpaceBadges.git
cd SpaceBadges
swift test
bash scripts/build.sh
bash scripts/run.sh
```

1. **SpaceBadges 許可待ち** in the menu bar means SpaceBadges needs Accessibility permission. The app menu is in Japanese.
2. Open **System Settings → Privacy & Security → Accessibility**. Add and enable **SpaceBadges**. Use `open -R "$PWD/dist/SpaceBadges.app"` to locate the app. Terminal needs no permission.
3. Run `bash scripts/run.sh --check`. Look for `gui=true` and `trusted=true`. On a normal desktop, `probe=idle` is expected.
4. Put an app in full screen, open Mission Control with Control + ↑ and expand the top strip. Click a Space or press Esc to dismiss. Select **一時停止** to pause, **有効にする** to resume, or **SpaceBadgesを終了** to quit.

From v0.4.3, if the switch is on but the app still reports denied access, choose **SpaceBadges → オンでも未許可のとき… → Finderで表示**. This selects the running copy in Finder. Re-add that copy in Accessibility if needed. The app stores one local fingerprint of the last allowed signing requirement to help explain changes. Only macOS can authorize access.

Keep the locally signed app in `dist/`. On subsequent launches, run `bash scripts/run.sh`. Stop it with `bash scripts/run.sh --stop`. If permission stops working after a rebuild, remove the old SpaceBadges entry in Accessibility and add the current app again. To uninstall, quit the app, remove that permission and delete the cloned folder.

## Displays, appearance and privacy

- SpaceBadges monitors the expanded Spaces bar on each display. It drops stale badges when the display configuration changes and skips any row it cannot safely assign. Layout and mixed scale factors have synthetic test coverage. A physical multi-monitor test is pending.
- The first line in **SpaceBadges** shows the version and connected display count. For intermittent issues, select **全件と性能を診断（30秒）**, expand the Spaces bars and then check **画面ごとの診断結果** after 30 seconds. It shows the peak number of simultaneously expanded displays, draw requests and interrupted reads. Screen numbers are temporary. The three-display failure tests use synthetic data.
- In **SpaceBadges → バッジの設定**, choose **表示形式** (icon and name, icon only or name only), **サイズ** (size), or **背景の濃さ** (background opacity). **初期値に戻す** resets these preferences. Changes are saved locally.
- **同じアプリのときだけウインドウ名を表示** adds a short title to distinguish repeated full-screen apps when the individual window can be identified. It is off by default. When enabled, titles may be visible to anyone viewing your screen. They are omitted for icon-only mode, small thumbnails and Split View.
- In v0.4.5, if a badge is still requested but missing from the active Space’s visible window list twice in a row, SpaceBadges recreates that panel once. Recovery on a physical three-display setup still needs verification.
- Two Terminal badges on one display were still missing in a v0.4.3 field test. The test app reproduced a successful but empty window list during Mission Control. Starting in v0.4.4, SpaceBadges checks window geometry and exact entries in the app’s English or Japanese Window menu for unresolved groups. It does not activate menu items or show window titles from this fallback. Reading a separate app’s menu and displaying both badges on a three-display MacBook Pro still need live verification.
- SpaceBadges works offline. It may compare full-screen window titles in memory and does not save them or record the screen. Optional 30-second diagnostics store counts, relative timings, geometry, anonymous IDs and match reasons locally under `.local/`. To report a problem, share reproduction steps, OS version, display count, language and expected vs. actual counts. Please omit private screenshots and raw diagnostics.

The v0.4.6 preview handles cases where macOS lists more large Terminal windows than full-screen tiles. It requires complete menu matches for the unresolved tiles and checks repeated titles by occurrence count. Live verification is pending. If the default diagnostic folder is unwritable, reports go to `~/Library/Application Support/SpaceBadges/`.
