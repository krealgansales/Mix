<p align="center">
  <img src="Resources/Icon.png" alt="Mix" width="112">
</p>

<h1 align="center">Mix</h1>
<p align="center">Per-app volume control that feels built into macOS.</p>
<p align="center">
  <a href="https://github.com/krealgansales/Mix/raw/refs/heads/main/downloads/Mix-0.1.6-Mac.zip"><strong>Download Mix 0.1.6 for Apple silicon</strong></a>
  · <a href="README.ru.md">По-русски</a> · <a href="#languages">🌐 52 guides</a>
</p>
<p align="center">Free · macOS 26 · Apple silicon</p>

<p align="center">
  <a href="https://github.com/krealgansales/Mix/raw/refs/heads/main/media/Mix-10s.mp4"><img src="media/Mix.gif" width="768" alt="Mix lowers Safari and mutes Telegram while Music stays at 76%."></a>
</p>
<p align="center">
  10 seconds with sound · <a href="https://github.com/krealgansales/Mix/raw/refs/heads/main/media/Mix-10s.mp4">Landscape</a> · <a href="https://github.com/krealgansales/Mix/raw/refs/heads/main/media/Mix-10s-Vertical.mp4">Portrait</a>
</p>

We set out to build the **most native-looking volume mixer for macOS**. Mix lives in the menu bar, with a Liquid Glass panel, familiar app icons and one slider per app. No Dock icon, accounts or extra drivers.

Turn down a browser while listening to music, or mute a game without muting a call. Press **Control + Option + M** to open Mix from anywhere. You can set an app's level before it starts playing.

This early build supports stereo output. The download is ad hoc signed and has not been notarized by Apple. [See installation notes](#get-started).

## Quick volume in 0.1.6

Hold **Option (⌥)** and press **1–9** or **0** for the tenth app. A numbered list appears at the top right. Keep holding Option to switch apps with another digit and press **↑ / ↓** to adjust the highlighted app by 5 percentage points. Release Option to close the list.

The shortcuts follow the current All or Playing filter. The regular menu stays unnumbered. If you use Option with digits to type special characters, turn off **Volume ⌥1–0 ↑↓** in the **…** menu.

## Language and keyboard focus

Mix follows your Mac’s preferred languages at launch. All 52 guides now have a matching interface, including the system audio permission explanation. Serbian includes both Cyrillic and Latin, and Chinese includes both Simplified and Traditional. English is the fallback. After a language change, quit and reopen Mix. To use a different language just for Mix, go to **System Settings → General → Language & Region → Applications**.

The focused slider now highlights its round thumb instead of outlining the entire track. Keyboard controls still work. To update, quit the previous version and replace Mix.app in Applications.

## Get started

1. Unzip the [Mac download](https://github.com/krealgansales/Mix/raw/refs/heads/main/downloads/Mix-0.1.6-Mac.zip), move **Mix.app** to Applications and open it. Close any previous version first.
2. Click the three sliders in the menu bar or press **⌃⌥M**. Mix has no Dock icon.
3. Start playing audio. Drag an app's slider and allow system audio access when macOS asks. Restart Mix if prompted.

The download is ad hoc signed and has not been notarized by Apple. macOS may block it. You can [build locally](#build-locally) from the source below. A [SHA-256 checksum](downloads/SHA256SUMS) is available for the ZIP.

## Controls

| Control | Action |
| --- | --- |
| Top slider | Adjust the current output device when it supports software volume |
| All / Playing | Show open apps or only those with active output streams |
| Speaker button | Mute an app and restore its previous volume |
| Left / right arrow | Adjust the focused slider by five percentage points |
| … | Remember or reset app levels, reposition the icon, open settings or quit |

If the icon is hidden behind the camera housing, use **⌃⌥M** or reopen Mix in Spotlight, then choose **… → Move icon closer to clock**.

## How it works

The panel uses SwiftUI and AppKit. Mix uses Core Audio process taps and a private aggregate device for each app with an adjusted level. A C callback applies gain in memory. Apps at 100% use their normal audio path. No separate audio driver is required.

Mix does not save or upload audio. Remembered levels are stored locally. Quitting releases the taps and leaves the Mac's master volume where you set it.

## Build locally

Install Xcode Command Line Tools with the macOS 26 SDK. From the project folder run

```sh
bash test.sh
bash build.sh
open build/Mix.app
```

The build uses Swift, Clang and system frameworks. The tests cover the audio buffer math, mute restoration, app grouping, routing decisions, language selection and localized strings. Testing permissions and hardware playback requires an interactive Mac session.

## Limitations

- Tabs in a browser share one level. Some helper processes can appear under a different app.
- A new stream or output change may take a moment to pick up a saved level.
- Separate app output devices, protected playback and unusual multichannel layouts may bypass mixing or be unsupported.
- If an app goes silent unexpectedly, return its slider to 100% or quit Mix and check system audio permissions.

When reporting a problem, include your macOS version, output device, the affected app and steps to reproduce it. Please leave private recordings out of reports.

## Languages

Choose your setup guide. The interface uses the same labels as the guide for your language.

| [English](README.md) | [Русский](README.ru.md) | [العربية](docs/ar.md) | [Azərbaycanca](docs/az.md) |
| --- | --- | --- | --- |
| [Беларуская](docs/be.md) | [Български](docs/bg.md) | [বাংলা](docs/bn.md) | [Català](docs/ca.md) |
| [Čeština](docs/cs.md) | [Dansk](docs/da.md) | [Deutsch](docs/de.md) | [Ελληνικά](docs/el.md) |
| [Español](docs/es.md) | [Eesti](docs/et.md) | [فارسی](docs/fa.md) | [Suomi](docs/fi.md) |
| [Filipino](docs/fil.md) | [Français](docs/fr.md) | [עברית](docs/he.md) | [हिन्दी](docs/hi.md) |
| [Hrvatski](docs/hr.md) | [Magyar](docs/hu.md) | [Հայերեն](docs/hy.md) | [Bahasa Indonesia](docs/id.md) |
| [Italiano](docs/it.md) | [日本語](docs/ja.md) | [ქართული](docs/ka.md) | [Қазақша](docs/kk.md) |
| [한국어](docs/ko.md) | [Lietuvių](docs/lt.md) | [Latviešu](docs/lv.md) | [Македонски](docs/mk.md) |
| [Bahasa Melayu](docs/ms.md) | [Norsk bokmål](docs/nb.md) | [Nederlands](docs/nl.md) | [Polski](docs/pl.md) |
| [Português](docs/pt.md) | [Română](docs/ro.md) | [Slovenčina](docs/sk.md) | [Slovenščina](docs/sl.md) |
| [Shqip](docs/sq.md) | [Srpski](docs/sr.md) | [Svenska](docs/sv.md) | [Kiswahili](docs/sw.md) |
| [ไทย](docs/th.md) | [Türkçe](docs/tr.md) | [Українська](docs/uk.md) | [اردو](docs/ur.md) |
| [O‘zbekcha](docs/uz.md) | [Tiếng Việt](docs/vi.md) | [简体中文](docs/zh-Hans.md) | [繁體中文](docs/zh-Hant.md) |
