import XCTest
@testable import Wallpy

/// Spanish text is the key; English and Catalan must cover exactly the same keys.
final class TranslationTests: XCTestCase {
    func testTablesHaveTheSameKeys() {
        let en = Set(Translations.en.keys), ca = Set(Translations.ca.keys)
        XCTAssertEqual(en.subtracting(ca).sorted(), [], "Missing in Catalan")
        XCTAssertEqual(ca.subtracting(en).sorted(), [], "Missing in English")
    }

    func testNoEmptyTranslations() {
        for (name, table) in [("en", Translations.en), ("ca", Translations.ca)] {
            let empty = table.filter { $0.value.trimmingCharacters(in: .whitespaces).isEmpty }.keys.sorted()
            XCTAssertEqual(empty, [], "Empty translations in \(name)")
        }
    }

    /// A translation with other placeholders than its key crashes or prints garbage in `String(format:)`.
    func testPlaceholdersMatch() {
        for (name, table) in [("en", Translations.en), ("ca", Translations.ca)] {
            for (key, value) in table {
                XCTAssertEqual(placeholders(in: value), placeholders(in: key), "\(name): \(key)")
            }
        }
    }

    /// Every literal passed to `tr("…")` in the sources has a translation.
    func testEveryUsedKeyIsTranslated() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Wallpy")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)

        let call = try NSRegularExpression(pattern: #"\btr\("((?:[^"\\]|\\.)*)""#)
        var used = Set<String>()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in call.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                used.insert(unescape(String(text[Range(match.range(at: 1), in: text)!])))
            }
        }
        XCTAssertGreaterThan(used.count, 100)
        XCTAssertEqual(used.subtracting(Translations.en.keys).sorted(), [], "tr() keys without translation")
    }

    /// Format specifiers in order: "%@ de %d" → ["%@", "%d"].
    private func placeholders(in text: String) -> [String] {
        let clean = text.replacingOccurrences(of: "%%", with: "")
        let regex = try! NSRegularExpression(pattern: #"%[-+0 #]*\d*(?:\.\d+)?l{0,2}[@dfsu]"#)
        return regex.matches(in: clean, range: NSRange(clean.startIndex..., in: clean))
            .map { String(clean[Range($0.range, in: clean)!]) }
    }

    /// Source-level escapes of a Swift string literal → the string itself.
    private func unescape(_ literal: String) -> String {
        literal.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
