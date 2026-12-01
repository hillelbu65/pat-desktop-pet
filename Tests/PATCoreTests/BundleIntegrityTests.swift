import XCTest
import PATCore
#if os(macOS)
import Foundation
import Security
#endif

final class BundleIntegrityTests: XCTestCase {
    #if os(macOS)
    func testModifiedBundleFailsThePinnedLeafCheck() throws {
        let work = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("pat-integrity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let keychain = work.appendingPathComponent("integrity.keychain-db")
        let identity = "PAT Integrity Test"
        let password = "integrity-test-password"
        let previous = (try? run(["/usr/bin/security", "default-keychain"]))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        defer {
            if let previous, !previous.isEmpty {
                _ = try? run(["/usr/bin/security", "default-keychain", "-s", previous])
            }
            _ = try? run(["/usr/bin/security", "delete-keychain", keychain.path])
        }

        try run(["/usr/bin/security", "create-keychain", "-p", password, keychain.path])
        try run(["/usr/bin/security", "unlock-keychain", "-p", password, keychain.path])
        try run(["/usr/bin/security", "default-keychain", "-s", keychain.path])

        let key = work.appendingPathComponent("key.pem")
        let cert = work.appendingPathComponent("cert.pem")
        let p12 = work.appendingPathComponent("cert.p12")
        let config = work.appendingPathComponent("cert.cfg")
        try """
        [ req ]
        distinguished_name = req_distinguished_name
        x509_extensions = v3_codesign
        prompt = no
        [ req_distinguished_name ]
        CN = \(identity)
        [ v3_codesign ]
        basicConstraints = critical,CA:FALSE
        keyUsage = critical,digitalSignature
        extendedKeyUsage = critical,codeSigning
        subjectKeyIdentifier = hash
        """.write(to: config, atomically: true, encoding: .utf8)
        try run([
            "/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048",
            "-keyout", key.path, "-out", cert.path, "-days", "1", "-nodes",
            "-config", config.path, "-extensions", "v3_codesign",
        ])
        try run([
            "/usr/bin/openssl", "pkcs12", "-export",
            "-inkey", key.path, "-in", cert.path, "-out", p12.path,
            "-name", identity, "-passout", "pass:\(password)",
        ])
        try run([
            "/usr/bin/security", "import", p12.path,
            "-k", keychain.path, "-P", password, "-A", "-f", "pkcs12",
            "-T", "/usr/bin/codesign", "-T", "/usr/bin/security",
        ])
        try run([
            "/usr/bin/security", "set-key-partition-list",
            "-S", "apple-tool:,apple:,codesign:", "-s", "-k", password, keychain.path,
        ])
        let listed = try run(["/usr/bin/security", "list-keychains", "-d", "user"])
        var search = [keychain.path]
        for line in listed.split(whereSeparator: \.isNewline) {
            let path = line.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !path.isEmpty { search.append(path) }
        }
        try run(["/usr/bin/security", "list-keychains", "-d", "user", "-s"] + search)
        let found = try run(["/usr/bin/security", "find-certificate", "-c", identity, "-Z", keychain.path])
        let leaf = found
            .split(whereSeparator: \.isNewline)
            .first { $0.contains("SHA-1 hash:") }
            .map { line -> String in
                let value = line.components(separatedBy: "SHA-1 hash:").last ?? ""
                return value.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces).uppercased()
            }
        let leafHash = try XCTUnwrap(leaf)
        XCTAssertFalse(leafHash.isEmpty)

        let app = work.appendingPathComponent("Intact.app")
        let macOSDir = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let binary = macOSDir.appendingPathComponent("Intact")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/echo"), to: binary)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleExecutable</key><string>Intact</string>
        <key>CFBundleIdentifier</key><string>test.bundle.integrity</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        </dict></plist>
        """
        try plist.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
        let requirement = "designated => identifier \"test.bundle.integrity\" and \(BundleIntegrity.requirementText(leaf: leafHash))"
        try run([
            "/usr/bin/codesign", "--force", "--options", "runtime", "--timestamp=none",
            "--sign", identity, "--keychain", keychain.path,
            "--identifier", "test.bundle.integrity",
            "-r=\(requirement)",
            app.path,
        ])

        XCTAssertTrue(BundleIntegrity.matches(bundle: app, pinnedLeaf: leafHash))
        let info = app.appendingPathComponent("Contents/Info.plist")
        let original = try String(contentsOf: info, encoding: .utf8)
        try (original + "\n").write(to: info, atomically: true, encoding: .utf8)
        XCTAssertFalse(BundleIntegrity.matches(bundle: app, pinnedLeaf: leafHash))
    }

    @discardableResult
    private func run(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: arguments[0])
        process.arguments = Array(arguments.dropFirst())
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let error = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw NSError(
                domain: "BundleIntegrityTests",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: error.isEmpty ? text : error]
            )
        }
        return text + error
    }
    #endif
}
