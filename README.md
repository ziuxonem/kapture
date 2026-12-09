<p align="center"><img src="pics/icon.png" width="128" height="128" alt="Kapture icon: viewfinder corners around 文 turning into A"></p>

<h1 align="center">Kapture</h1>

<p align="center"><em>Kapture</em> is a play on “capture”: drag over any text on your screen, in any language, and read it in English.</p>

A small menu bar app for macOS. Select an area of the screen, or copy some text, and Kapture extracts the text and translates it: to English by default, or to any language you pick. Text recognition and translation both run on your Mac with Apple's own frameworks, so nothing is sent to a server. It is pure Swift/SwiftUI with no third-party dependencies.

<p align="center"><img src="pics/result-window.png" width="520" alt="Kapture's result window: a captured Japanese sentence, the extracted text, From and To language menus, and the English translation"></p>

## Features

### Capture and translate
- **Select any area** with ⌘⇧2 or a click on the menu bar icon. You get the familiar macOS crosshair: drag a rectangle, press Space to pick a whole window, or Esc to cancel.
- **Text recognition** with Apple's Vision framework detects the language by itself. If nothing is found, Kapture tries again on an enlarged copy, which helps with small text and tight selections.
- **Translation to English** (or any language you pick) with Apple's Translation framework. The source language is detected for you; if that guess fails on short or mixed text, Kapture lets macOS detect it instead. Text already in the target language is shown as is.
- **Choose the from and to languages** in the result window. **From** is Auto-detect by default; pick a language when detection gets it wrong, and Kapture also reads the next capture's text as that language. **To** is English by default. Changing either re-translates right away, the ⇄ button swaps them, and your choice is kept for later captures.
- **Japanese, Chinese and Korean** are recognized and translated like any other language. Kanji-only Japanese with any kana nearby is treated as Japanese, not Chinese.
- **The result window** shows the captured area, the extracted text and the translation, each with a Copy button. Both texts can be edited: fix a misread word in the extracted text and Kapture translates it again once you stop typing. It floats above other windows until you click elsewhere or switch apps, takes keyboard focus without pulling it away from the app you're in, closes with Esc, and works over full-screen apps.

### Translate copied text
- **⌘C ⌘C:** press ⌘C twice quickly in any app and Kapture translates what you copied. It watches only the clipboard's change counter, so it needs no Accessibility or Input Monitoring permission and reads the clipboard only after a double copy.
- **Translate Clipboard** in the menu translates whatever is already copied.
- Turn ⌘C ⌘C on or off with **Translate on ⌘C ⌘C** in the menu.

### Menu bar
- **Click** the icon to capture, **right-click** (or ⌃-click) for the menu.
- No Dock icon and no main window: Kapture stays out of the way until you need it.

### Privacy
- Screenshots are kept only in memory; the temporary file from the crosshair is deleted right away.
- A diagnostic log at `~/Library/Logs/Kapture.log` records each step's sizes, languages and errors, never the captured or translated text.

## Keyboard shortcuts

| Action | Keys |
|---|---|
| Select an area and translate | ⌘⇧2 |
| Translate copied text | ⌘C ⌘C (twice quickly) |
| In the crosshair: whole window / cancel | Space / Esc |
| Close the result window | Esc |

## Permissions

Kapture needs **Screen Recording** to read text from other apps' windows. On the first capture it asks for it and opens the right page in System Settings: turn on Kapture under Privacy & Security → Screen & System Audio Recording, then quit and reopen it. Without the permission macOS captures only the desktop wallpaper.

Languages you haven't translated from before may need a one-time download; macOS offers it the first time.

## Download

Get the latest `Kapture-<version>.zip` from [Releases](https://github.com/ziuxonem/kapture/releases), unzip it and move `Kapture.app` to Applications. Kapture isn't notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings → Privacy & Security and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Kapture.app` once.

## Requirements

- macOS 15 or later (for the Translation framework)
- Xcode command line tools (Swift 6 toolchain)

## Build

```sh
./build.sh
```

This builds Kapture, installs it to `/Applications` (quitting the running copy first) and launches it. No app bundle is left in the project folder.

The build uses a shared Swift module cache at `~/may/app/swift-module-cache`, which is created if missing. Edit `build.sh` to put it somewhere else.

If a code-signing certificate named "Kapture Local Signing" (or "Screen2Text Local", from the app's earlier name) is in your login keychain, the app is signed with it. A stable signature keeps macOS's Screen Recording permission across rebuilds. Otherwise the app is signed ad hoc, and macOS asks for the permission again after every build.

To make a release build, run `scripts/release.sh`. It builds one universal app for Apple silicon and Intel, signs it ad hoc and zips it to `.build/dist/Kapture-<version>.zip`. The version comes from `Resources/Info.plist`.

The icon is drawn by `scripts/make_icon.swift`, which writes `Resources/AppIcon.icns` and `pics/icon.png`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You may use, change and share Kapture for any non-commercial purpose. Commercial use is not permitted.
