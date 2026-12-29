import Foundation

@main
struct LocalizationTests {
    static func main() throws {
        let bundle = Bundle.main
        let paths = try FileManager.default.contentsOfDirectory(atPath: "docs")
        let languages = Set(["en", "ru", "sr-Latn"] + paths.filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) })
        let keys = Set(Message.allCases.map(\.rawValue))
        let usage = "NSAudioCaptureUsageDescription"
        let available = bundle.localizations
        precondition(Set(available) == languages, "Check guides and bundled localizations")
        func table(_ lang: String, _ file: String) throws -> [String:String] {
            let url = bundle.resourceURL!.appendingPathComponent(lang + ".lproj/" + file + ".strings")
            let data = try Data(contentsOf: url)
            return try PropertyListSerialization.propertyList(from:data,format:nil) as! [String:String]
        }
        for lang in languages.sorted() {
            let labels = try table(lang,"Localizable")
            let info = try table(lang,"InfoPlist")
            precondition(Set(labels.keys) == keys, lang + " has missing or extra keys")
            precondition(labels.values.allSatisfy { !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty })
            precondition(info[usage]?.contains("Mix") == true, "Missing permission text for " + lang)
            precondition(info["NSAppleEventsUsageDescription"]?.contains("Apple Music") == true, lang)
            let match = Bundle.preferredLocalizations(from: available, forPreferences:[lang]).first
            precondition(match == lang, "Wrong localization for " + lang + " -> " + String(describing: match))
        }
        for (locale,expected) in ["en-GB":"en", "uk-UA":"uk", "ru-RU":"ru", "fr-CA":"fr",
                                  "pt-BR":"pt","zh-Hans-CN":"zh-Hans","zh-Hant-TW":"zh-Hant",
                                  "sr-Latn-RS":"sr-Latn","sr-Cyrl-RS":"sr","ar-SA":"ar","he-IL":"he","de-AT":"de"] {
            let match = Bundle.preferredLocalizations(from:available,forPreferences:[locale]).first
            precondition(match == expected, "Regional match failed for " + locale)
        }
        print("PASS: \(languages.count) localizations, \(keys.count) UI keys per locale, permission prompts and regional matching")
        let selected = bundle.preferredLocalizations.first!
        let local = try table(selected,"Localizable")
        let localInfo = try table(selected,"InfoPlist")
        for key in Message.allCases { precondition(key.text == local[key.rawValue], key.rawValue) }
        precondition(bundle.object(forInfoDictionaryKey:usage) as? String == localInfo[usage])
        print("Selected", selected, Message.apps.text, percent(0.13))
    }
}
