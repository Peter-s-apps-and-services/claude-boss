import CryptoKit
import Foundation
import Testing

/// The bundled fonts are the pinned upstream files (Resources/Fonts/SHA256SUMS), each family
/// ships its OFL license, and bundle.sh copies the folder into the app.
struct FontFilesTests {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func bundledFontsMatchPinnedChecksums() throws {
        let dir = repo.appendingPathComponent("Resources/Fonts")
        let sums = try String(contentsOf: dir.appendingPathComponent("SHA256SUMS"), encoding: .utf8)
        let lines = sums.split(separator: "\n").map { $0.split(separator: " ", omittingEmptySubsequences: true) }
        #expect(lines.count == 9)
        for l in lines {
            let data = try Data(contentsOf: dir.appendingPathComponent(String(l[1])))
            let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #expect(hex == String(l[0]), "\(l[1]) differs from its pinned checksum")
        }
        let ttf = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".ttf") }
        #expect(Set(ttf) == Set(lines.map { String($0[1]) }), "every .ttf is pinned in SHA256SUMS")
        for lic in ["OFL-JetBrainsMono.txt", "OFL-IBMPlex.txt"] {
            let text = try String(contentsOf: dir.appendingPathComponent(lic), encoding: .utf8)
            #expect(text.contains("SIL Open Font License, Version 1.1"))
        }
        let bundle = try String(contentsOf: repo.appendingPathComponent("scripts/bundle.sh"), encoding: .utf8)
        #expect(bundle.contains("cp -R Resources/Fonts"))
    }
}
