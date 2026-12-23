<p align="center">
  <img src="Resources/Icon.png" alt="Mix" width="112">
</p>

<h1 align="center">Mix</h1>
<p align="center">Per-app volume control that feels built into macOS.</p>
<p align="center">
  <a href="https://github.com/krealgansales/Mix/raw/refs/heads/main/downloads/Mix-0.1.2-Mac.zip"><strong>Download Mix 0.1.2 for Apple silicon</strong></a>
  · <a href="README.ru.md">По-русски</a>
</p>

We set out to build the **most native-looking volume mixer for macOS**. Mix lives in the menu bar, with a Liquid Glass panel, familiar app icons and one slider per app. No Dock icon, accounts or extra drivers.

Turn down a browser while listening to music, or mute a game without muting a call. Press **Control + Option + M** to open Mix from anywhere. You can set an app's level before it starts playing.

**Requirements** · macOS 26 on Apple silicon. The interface is currently in Russian. This is an early build for stereo output.

## Get started

1. Unzip the [Mac download](https://github.com/krealgansales/Mix/raw/refs/heads/main/downloads/Mix-0.1.2-Mac.zip), move **Mix.app** to Applications and open it. Close any previous version first.
2. Click the three sliders in the menu bar or press **⌃⌥M**. Mix has no Dock icon.
3. Start playing audio. Drag an app's slider and allow system audio access when macOS asks. Restart Mix if prompted.

The download is ad hoc signed and has not been notarized by Apple. macOS may block it. You can [build locally](#build-locally) from the source below. A [SHA-256 checksum](downloads/SHA256SUMS) is available for the ZIP.

## Controls

| Control | Action |
| --- | --- |
| Top slider | Adjust the current output device when it supports software volume |
| Все / Со звуком | Show open apps or only those with active output streams |
| Speaker button | Mute an app and restore its previous volume |
| Left / right arrow | Adjust the focused slider by five percentage points |
| … | Remember or reset app levels, reposition the icon, open settings or quit |

If the icon is hidden behind the camera housing, use **⌃⌥M** or reopen Mix in Spotlight, then choose **… → Переместить значок ближе к часам**.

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

The build uses Swift, Clang and system frameworks. The tests cover the audio buffer math, mute restoration, app grouping and routing decisions. Testing permissions and hardware playback requires an interactive Mac session.

## Limitations

- Tabs in a browser share one level. Some helper processes can appear under a different app.
- A new stream or output change may take a moment to pick up a saved level.
- Separate app output devices, protected playback and unusual multichannel layouts may bypass mixing or be unsupported.
- If an app goes silent unexpectedly, return its slider to 100% or quit Mix and check system audio permissions.

When reporting a problem, include your macOS version, output device, the affected app and steps to reproduce it. Please leave private recordings out of reports.
