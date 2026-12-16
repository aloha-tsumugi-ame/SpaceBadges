# SpaceBadges for macOS

[日本語](../README.md) · [MIT license](../LICENSE)

SpaceBadges adds app icons and names to the expanded Spaces bar in Mission Control. You can scan the row without hovering over each thumbnail. A Split View Space gets one badge with both apps, provided both sides can be identified.

![Illustration of a desktop, full-screen apps and a Split View pair](preview.png)

*This illustration uses fictional apps and the actual badge renderer.*

## Quick start

[**Download the macOS universal ZIP (v0.3.0)**](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.3.0/SpaceBadges-v0.3.0-macOS-universal.zip) · [Release notes](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/tag/v0.3.0) · [SHA-256](https://github.com/aloha-tsumugi-ame/SpaceBadges/releases/download/v0.3.0/SpaceBadges-v0.3.0-macOS-universal.zip.sha256)

1. Extract the ZIP, move the SpaceBadges folder to a permanent location and open **SpaceBadges.app**.
2. If **SB !** appears, go to **System Settings → Privacy & Security → Accessibility** and enable that copy of SpaceBadges. Choose **許可を再確認** in the SB menu.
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

1. **SB !** in the menu bar means SpaceBadges needs Accessibility permission. The app menu is in Japanese.
2. Open **System Settings → Privacy & Security → Accessibility**. Add and enable **SpaceBadges**. Use `open -R "$PWD/dist/SpaceBadges.app"` to locate the app. Terminal needs no permission.
3. Run `bash scripts/run.sh --check`. Look for `gui=true` and `trusted=true`. On a normal desktop, `probe=idle` is expected.
4. Put an app in full screen, open Mission Control with Control + ↑ and expand the top strip. Click a Space or press Esc to dismiss. Select **一時停止** to pause, **有効にする** to resume, or **SpaceBadgesを終了** to quit.

Keep the locally signed app in `dist/`. On subsequent launches, run `bash scripts/run.sh`. Stop it with `bash scripts/run.sh --stop`. If permission stops working after a rebuild, remove the old SpaceBadges entry in Accessibility and add the current app again. To uninstall, quit the app, remove that permission and delete the cloned folder.

## Scope and privacy

- The app targets the primary display. A regular desktop with windows tiled side by side has no badge. Smaller tiles can show icons only. Ambiguous matches and incomplete pairs are skipped.
- Accessibility data varies across macOS versions and languages. Multiple full-screen windows from one app and Split View pairs can go unidentified. On macOS 26.5.1 in Japanese, v0.3.0 displayed eight badges at once. The two app names, icons and order within one Split View badge were also visually confirmed. In a separate test, two full-screen Spaces from the same app were both skipped. The main branch continues checking other apps when one fails to respond. The effect on this multi-window case still needs a live retest.
- The app works offline. It reads Accessibility information and may compare full-screen window titles in memory to resolve ambiguous Space labels. It does not record the screen or save those titles.
- Optional 30-second diagnostics store counts, relative timings, geometry, anonymous IDs and match reasons locally under `.local/`. To report a problem, share reproduction steps, OS version, display count, language and expected vs. actual counts. Please omit private screenshots and raw diagnostics.
