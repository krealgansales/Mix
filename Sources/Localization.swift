import Foundation

// Bundle follows macOS language preferences, including overrides for Mix.
enum Message: String, CaseIterable {
    case apps, all, playing, volume, mute, unmute, reset, open, busy, move
    case remember, resetAll, sound, permission, quit, options, quiet, empty, play, retry
    case noDevice, output, changed, access, failed, stereo, memory, stream, format

    var text: String { Bundle.main.localizedString(forKey: rawValue, value: nil, table: nil) }

    func forSource(_ name: String) -> String {
        text + " · \u{2068}" + name + "\u{2069}"
    }
}

func percent(_ level: Float) -> String {
    Double(level).formatted(.percent.precision(.fractionLength(0)))
}
