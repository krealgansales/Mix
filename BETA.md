# Mix 0.2.0 beta

This branch is for testing on Apple silicon with macOS 26. The main release is unchanged. Download the artifact for the latest successful run on this branch while signed in to GitHub. Extract both archives, quit the existing copy of Mix and run the test app separately. The app is ad hoc signed. Keep the stable copy for rollback.

## Apple Music

Open Music, then enable **… → Apple Music ↔ Mix**. Allow macOS Automation if prompted. The first connection multiplies Music’s volume setting by its current Mix percentage, rounded to the nearest whole number. A player at 80% with Mix at 50% starts at 40%. Perceived loudness may differ. The app then uses Music’s own volume control, including for changes made with Option and the arrow keys. This avoids a second gain stage. Disabling the link or quitting Mix leaves Music’s setting in place. Reset All affects Mix gains only. If initial access is refused, the existing Mix route stays in place. To grant access later use System Settings → Privacy & Security → Automation.

## Listening checklist

Start with low system volume. Use an ordinary audio file you can share for the streaming test.

1. With direct control off, set Music to 50% in Mix. Press the Mac volume keys several times. Listen for interruptions and confirm the app level stays at 50%.
2. Turn on direct control. Set Music to 50%. Check that the player slider follows, then change it in Music and check Mix. Repeat the key test on speakers and AirPods. Try disconnecting and reconnecting AirPods and opening the microphone.
3. Test another player at 35%. Mute it, press volume down for that app, then unmute. The previous setting should return. Confirm that 100% releases the tap. Hold Option, press a digit, change levels and release Option. The panel should disappear.
4. Ask a listener to compare the sound in a Discord screen share at two source levels. A local mute is not a guarantee of silence in a screen share. Mix does not intercept Discord’s outgoing stream.

## Local diagnostics

Choose **… → Core Audio** to copy session counters. Compare before and after the key test, using the same device and apps. No audio, device names, app list, or account identifiers are copied or sent.

- **active / starts** count live and successfully started taps. Adjusting system volume alone should leave starts unchanged.
- **stalls / failures** count detected stalls and current route errors.
- **irregularBuffers / outputGaps** count uneven or invalid buffers and jumps in output sample timestamps. They are diagnostic hints. They cannot detect every audible dropout.
- **directMusic** indicates the selected Music mode. Other apps may still be using taps.

## Быстрая проверка

Запусти «Музыку», открой **Mix → … → Apple Music ↔ Mix** и разреши автоматизацию. При первом подключении Mix умножает громкость плеера на текущий процент Mix. Если в плеере было 80%, а в Mix 50%, получится 40%. Дальше оба ползунка управляют одним уровнем. При отключении связи и выходе из Mix плеер сохранит последнее значение.

На невысокой системной громкости выставь в Mix 50% для «Музыки» и несколько раз нажми клавиши громкости Mac. Сравни динамики и AirPods. Для диагностики нажми **… → Core Audio** до и после проверки. Команда копирует только технические счётчики. В Discord отдельно проверь звук со стороны зрителя. Локальное отключение звука не гарантирует тишину в трансляции.
