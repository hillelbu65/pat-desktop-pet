#if os(macOS)
import Foundation
import PATCore
import Security
import Sparkle

/// Sparkle finds and checks the signed update. PAT shows its own card and
/// never turns on Sparkle's silent install.
final class SparkleUpdateController: NSObject {
    let driver = PATSparkleDriver()
    private var updater: SPUUpdater?
    private var foundReply: ((SPUUserUpdateChoice) -> Void)?
    private var readyReply: ((SPUUserUpdateChoice) -> Void)?
    private var expectedSHA256 = ""
    private var pendingVersion = ""
    private var checksumOK = false
    private var signatureOK = false
    private var waitingForQuiet = false
    private var quietTimer: Timer?
    var currentVersion: String = "0.1.0"
    var installMode: UpdateInstallMode = .ask
    var isQuiet: () -> Bool = { false }
    var onOffer: ((UpdateOffer, Bool) -> Void)?
    var onClearOffer: (() -> Void)?
    var onStatus: ((String) -> Void)?
    var onInstalled: ((String) -> Void)?

    func start() {
        let updater = SPUUpdater(
            hostBundle: Bundle.main,
            applicationBundle: Bundle.main,
            userDriver: driver,
            delegate: nil
        )
        updater.automaticallyDownloadsUpdates = false
        updater.updateCheckInterval = 6 * 60 * 60
        self.updater = updater
        wire()
        do {
            try updater.start()
        } catch {
            onStatus?(UpdatePolicy.rejectionMessage(.unavailable))
        }
    }

    func setAutomaticChecks(_ enabled: Bool) {
        updater?.automaticallyChecksForUpdates = enabled
    }

    func checkNow() {
        driver.userInitiated = true
        updater?.checkForUpdates()
    }

    func chooseInstall() {
        guard let foundReply else { return }
        self.foundReply = nil
        foundReply(.install)
    }

    func chooseLater() {
        finishFound(.dismiss)
    }

    func chooseSkip() {
        finishFound(.skip)
        onClearOffer?()
    }

    private func finishFound(_ choice: SPUUserUpdateChoice) {
        foundReply?(choice)
        foundReply = nil
    }

    private func wire() {
        driver.onUserCheckStarted = { [weak self] in
            self?.driver.userInitiated = true
        }
        driver.onFound = { [weak self] item, reply in
            self?.receive(item, reply: reply)
        }
        driver.onReady = { [weak self] reply in
            self?.ready(reply)
        }
        driver.onDownloadExtracting = { [weak self] in
            self?.verifyDownload()
        }
        driver.onNotFound = { [weak self] in
            self?.driver.userInitiated = false
            self?.onStatus?(UpdatePolicy.rejectionMessage(.notNewer))
        }
        driver.onError = { [weak self] error in
            self?.driver.userInitiated = false
            self?.onStatus?(Self.message(for: error))
        }
    }

    private func receive(_ item: SUAppcastItem, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let version = item.displayVersionString
        let notes = item.itemDescription ?? ""
        let sha = Self.sha256(from: item) ?? ""
        expectedSHA256 = sha
        pendingVersion = version
        checksumOK = false
        signatureOK = false
        guard let url = item.fileURL else {
            reply(.dismiss)
            onStatus?(UpdatePolicy.rejectionMessage(.unavailable))
            return
        }
        let decision = UpdatePolicy.decide(
            currentVersion: currentVersion,
            remoteVersion: version,
            downloadURL: url,
            notes: notes,
            checksumMatches: !sha.isEmpty,
            designatedRequirementMatches: true
        )
        switch decision {
        case .failure(let reason):
            reply(reason == .notNewer ? .dismiss : .dismiss)
            if reason != .notNewer || driver.userInitiated {
                onStatus?(UpdatePolicy.rejectionMessage(reason))
            }
            driver.userInitiated = false
        case .success(let offer):
            foundReply = reply
            onOffer?(offer, driver.userInitiated)
            if foundReply != nil, installMode == .automatic, !driver.userInitiated {
                reply(.install)
                foundReply = nil
            }
        }
    }

    private func ready(_ reply: @escaping (SPUUserUpdateChoice) -> Void) {
        verifyDownload()
        guard checksumOK, signatureOK else {
            reply(.skip)
            onStatus?(
                checksumOK
                    ? UpdatePolicy.rejectionMessage(.signatureMismatch)
                    : UpdatePolicy.rejectionMessage(.checksumMismatch)
            )
            return
        }
        readyReply = reply
        waitingForQuiet = true
        quietTimer?.invalidate()
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.installIfQuiet()
        }
        RunLoop.main.add(timer, forMode: .common)
        quietTimer = timer
        installIfQuiet()
    }

    private func installIfQuiet() {
        guard waitingForQuiet, isQuiet(), let readyReply else { return }
        waitingForQuiet = false
        quietTimer?.invalidate()
        onInstalled?(pendingVersion)
        readyReply(.install)
        self.readyReply = nil
    }

    private func verifyDownload() {
        if !checksumOK, let zip = Self.recentFile(extensions: ["zip"]),
           let matches = try? UpdateInstaller.checksumMatches(file: zip, expectedHex: expectedSHA256), matches {
            checksumOK = true
        }
        if let app = Self.recentApp(), Self.requirementMatches(app) {
            signatureOK = true
        }
    }

    private static func requirementMatches(_ app: URL) -> Bool {
        if app.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL { return false }
        var owner: SecCode?
        guard SecCodeCopySelf([], &owner) == errSecSuccess, let owner else { return false }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(owner, [], &requirement) == errSecSuccess, let requirement else {
            return false
        }
        var candidate: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &candidate) == errSecSuccess, let candidate else {
            return false
        }
        return SecStaticCodeCheckValidity(candidate, [], requirement) == errSecSuccess
    }

    private static func recentFile(extensions: [String]) -> URL? {
        let roots = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        let cutoff = Date().addingTimeInterval(-20 * 60)
        var best: (URL, Date)?
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator {
                guard extensions.contains(url.pathExtension.lowercased()) else { continue }
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                guard modified >= cutoff else { continue }
                if best == nil || modified > best!.1 { best = (url, modified) }
            }
        }
        return best?.0
    }

    private static func recentApp() -> URL? {
        let roots = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        let cutoff = Date().addingTimeInterval(-20 * 60)
        var best: (URL, Date)?
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator {
                guard url.lastPathComponent == "PAT.app" else { continue }
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                guard modified >= cutoff else { continue }
                if best == nil || modified > best!.1 { best = (url, modified) }
            }
        }
        return best?.0
    }

    static func sha256(from item: SUAppcastItem) -> String? {
        if let notes = item.itemDescription {
            for line in notes.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let lower = trimmed.lowercased()
                if lower.hasPrefix("sha256:") {
                    let hex = trimmed.dropFirst(7).trimmingCharacters(in: .whitespaces)
                    if hex.count >= 64 { return String(hex.prefix(64)) }
                }
            }
        }
        return hex(in: item.propertiesDictionary)
    }

    private static func hex(in value: Any) -> String? {
        if let text = value as? String {
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.count == 64, cleaned.allSatisfy({ $0.isHexDigit }) { return cleaned }
        }
        if let dictionary = value as? [String: Any] {
            for (key, nested) in dictionary {
                if key.lowercased().contains("sha256"), let found = hex(in: nested) { return found }
                if let found = hex(in: nested) { return found }
            }
        }
        if let list = value as? [Any] {
            for nested in list {
                if let found = hex(in: nested) { return found }
            }
        }
        return nil
    }

    private static func message(for error: Error) -> String {
        let ns = error as NSError
        let text = (ns.localizedDescription + " " + ns.domain).lowercased()
        if ns.code == 403 || ns.code == 429 || text.contains("429") || text.contains("403") || text.contains("rate limit") {
            return UpdatePolicy.rejectionMessage(.rateLimited)
        }
        return UpdatePolicy.rejectionMessage(.unavailable)
    }
}

final class PATSparkleDriver: NSObject, SPUUserDriver {
    var userInitiated = false
    var onUserCheckStarted: (() -> Void)?
    var onFound: ((SUAppcastItem, @escaping (SPUUserUpdateChoice) -> Void) -> Void)?
    var onReady: ((@escaping (SPUUserUpdateChoice) -> Void) -> Void)?
    var onDownloadExtracting: (() -> Void)?
    var onNotFound: (() -> Void)?
    var onError: ((Error) -> Void)?

    func showUpdatePermissionRequest(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(
            SUUpdatePermissionResponse(
                automaticUpdateChecks: true,
                automaticUpdateDownloading: NSNumber(value: false),
                sendSystemProfile: false
            )
        )
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        _ = cancellation
        userInitiated = true
        onUserCheckStarted?()
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        _ = state
        onFound?(appcastItem, reply)
    }

    func showUpdateReleaseNotes(downloadData: SPUDownloadData) {}

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        onNotFound?()
        acknowledgement()
        userInitiated = false
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        onError?(error)
        acknowledgement()
        userInitiated = false
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        _ = cancellation
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}

    func showDownloadDidReceive(dataOfLength length: UInt64) {}

    func showDownloadDidStartExtractingUpdate() {
        onDownloadExtracting?()
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReadyToInstallAndRelaunch(_ reply: @escaping (SPUUserUpdateChoice) -> Void) {
        onReady?(reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        _ = applicationTerminated
        _ = retryTerminatingApplication
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        _ = relaunched
        acknowledgement()
    }

    func showUpdateInFocus() {}

    func dismissUpdateInstallation() {}
}
#endif
