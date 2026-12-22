import XCTest

/// The string tables in Resources, read from the source tree.
final class LocalizationTests: XCTestCase {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")

    private func languages() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
    }

    private func table(_ name: String, _ language: String) throws -> [String: String] {
        let url = resources.appendingPathComponent("\(language).lproj/\(name).strings")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try XCTUnwrap(plist as? [String: String], url.path)
    }

    /// "%@", "%lld", "%.2f"… as a sorted list; "%%" is a literal percent sign.
    private func placeholders(_ text: String) throws -> [String] {
        let pattern = try NSRegularExpression(pattern: #"%%|%[0-9$.]*(?:lld|ld|d|@|f)"#)
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { String(text[Range($0.range, in: text)!]) }
            .filter { $0 != "%%" }.sorted()
    }

    func testTheShippedLanguages() throws {
        XCTAssertEqual(try languages(), ["de", "en", "tr"])
        let info = try XCTUnwrap(NSDictionary(contentsOf: resources.appendingPathComponent("Info.plist")))
        XCTAssertEqual((info["CFBundleLocalizations"] as? [String])?.sorted(), try languages())
        XCTAssertEqual(info["CFBundleDevelopmentRegion"] as? String, "en")
    }

    func testEveryLanguageHasTheSameKeysAndPlaceholders() throws {
        for name in ["Localizable", "InfoPlist"] {
            let english = try table(name, "en")
            for language in try languages() {
                let other = try table(name, language)
                XCTAssertEqual(Set(other.keys), Set(english.keys), "\(language) \(name)")
                for (key, value) in other {
                    XCTAssertFalse(value.isEmpty, "\(language): \(key)")
                    XCTAssertEqual(try placeholders(value), try placeholders(english[key] ?? ""), "\(language): \(key)")
                }
            }
        }
    }

    /// A bare build has no tables and shows the keys, so the keys are the English text.
    func testEnglishIsItsOwnKey() throws {
        for (key, value) in try table("Localizable", "en") { XCTAssertEqual(value, key) }
        let info = try XCTUnwrap(NSDictionary(contentsOf: resources.appendingPathComponent("Info.plist")))
        for (key, value) in try table("InfoPlist", "en") { XCTAssertEqual(info[key] as? String, value, key) }
    }
}
