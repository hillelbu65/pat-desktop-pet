#if os(macOS)
import Foundation
import PATCore
import Security
import Sparkle

/// Sparkle finds a signed update. PAT checks the file Sparkle wrote, then asks.
/// Silent install stays off.
final class SparkleUpdateController: NSObject, SPUUpdaterDelegate {
    let driver = PATSparkleDriver()
    private var updater: SPUUpdater?
    private var foundReply: ((SPUUserUpdateChoice) -> Void)?
    private var readyReply: ((SPUUserUpdateChoice) -> Void)?
    private var expectedSHA256 = ""
    private var expectedFileName = ""
    private var pendingVersion = ""
    private var downloadDirectory: URL?
    private var installationDirectory: URL?
    private var filesBefore: Set<String> = []
    private var installationBefore: Set<String> = []
    private var downloadedZip: URL?
    private var actualSHA256: String?
    private var requirementMatches: Bool?
    private var waitingForQuiet = false
    private var quietTimer: Timer?
    var currentVersion: String = "0.1.0"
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
            delegate: self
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
            self?.readyReply = reply
            self?.settle()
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
        expectedSHA256 = Self.sha256(from: item) ?? ""
        expectedFileName = item.fileURL?.lastPathComponent ?? ""
        pendingVersion = version
        actualSHA256 = nil
        requirementMatches = nil
        downloadedZip = nil
        guard let url = item.fileURL else {
            reply(Self.choice(.unavailable))
            onStatus?(UpdatePolicy.rejectionMessage(.unavailable))
            return
        }
        switch UpdatePolicy.consider(
            currentVersion: currentVersion,
            remoteVersion: version,
            downloadURL: url,
            notes: notes
        ) {
        case .failure(let reason):
            reply(Self.choice(reason))
            if reason != .notNewer || driver.userInitiated {
                onStatus?(UpdatePolicy.rejectionMessage(reason))
            }
            driver.userInitiated = false
        case .success(let offer):
            guard !expectedSHA256.isEmpty, !expectedFileName.isEmpty else {
                reply(Self.choice(.checksumMismatch))
                onStatus?(UpdatePolicy.rejectionMessage(.checksumMismatch))
                return
            }
            foundReply = reply
            onOffer?(offer, driver.userInitiated)
        }
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        _ = updater
        _ = item
        if let name = request.url?.lastPathComponent, !name.isEmpty {
            expectedFileName = name
        }
        let directory = Self.persistentDownloadDirectory()
        let installation = Self.installationDirectory()
        downloadDirectory = directory
        installationDirectory = installation
        // Sparkle starts writing when this returns, so the "before" lists have to be taken now.
        filesBefore = Self.paths(in: directory)
        installationBefore = Self.paths(in: installation)
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        _ = updater
        _ = item
        let before = filesBefore
        let directory = downloadDirectory
        let name = expectedFileName
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let after = Self.paths(in: directory)
            guard let path = UpdatePolicy.exactNewFile(before: before, after: after, fileName: name) else {
                DispatchQueue.main.async {
                    self?.actualSHA256 = ""
                    self?.requirementMatches = false
                    self?.settle()
                }
                return
            }
            let zip = URL(fileURLWithPath: path)
            let actual = (try? Data(contentsOf: zip)).map(UpdateInstaller.sha256Hex(of:)) ?? ""
            DispatchQueue.main.async {
                self?.downloadedZip = zip
                self?.actualSHA256 = actual
                self?.settle()
            }
        }
    }

    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        _ = updater
        _ = item
        let before = installationBefore
        let directory = installationDirectory ?? Self.installationDirectory()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let after = Self.paths(in: directory)
            let created = after.subtracting(before).filter { URL(fileURLWithPath: $0).lastPathComponent == "PAT.app" }
            let app = created.count == 1 ? URL(fileURLWithPath: created.first!) : nil
            let matches = app.map(Self.requirementMatches) ?? false
            DispatchQueue.main.async {
                self?.requirementMatches = matches
                self?.settle()
            }
        }
    }

    private func settle() {
        guard let readyReply else { return }
        guard let actualSHA256 else { return }
        if case .failure(let hashFailure) = UpdatePolicy.verifyDownloaded(
            expectedSHA256: expectedSHA256,
            actualSHA256: actualSHA256,
            designatedRequirementMatches: true
        ), hashFailure == .checksumMismatch || hashFailure == .notHTTPS {
            self.readyReply = nil
            readyReply(Self.choice(.checksumMismatch))
            onStatus?(UpdatePolicy.rejectionMessage(.checksumMismatch))
            return
        }
        guard let requirementMatches else { return }
        switch UpdatePolicy.verifyDownloaded(
            expectedSHA256: expectedSHA256,
            actualSHA256: actualSHA256,
            designatedRequirementMatches: requirementMatches
        ) {
        case .failure(let reason):
            self.readyReply = nil
            readyReply(Self.choice(reason))
            onStatus?(UpdatePolicy.rejectionMessage(reason))
            return
        case .success:
            break
        }
        guard !waitingForQuiet else { return }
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

    private static func choice(_ rejection: UpdateRejection) -> SPUUserUpdateChoice {
        switch UpdatePolicy.failureResponse {
        case .dismiss:
            _ = rejection
            return .dismiss
        }
    }

    static func installationDirectory() -> URL {
        persistentDownloadDirectory()
            .deletingLastPathComponent()
            .appendingPathComponent("Installation", isDirectory: true)
    }

    static func persistentDownloadDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let bundle = Bundle.main.bundleIdentifier ?? "com.hilleldror.pat"
        return caches
            .appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent("org.sparkle-project.Sparkle", isDirectory: true)
            .appendingPathComponent("PersistentDownloads", isDirectory: true)
    }

    private static func paths(in directory: URL?) -> Set<String> {
        guard let directory else { return [] }
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var paths: Set<String> = []
        for case let url as URL in enumerator {
            paths.insert(url.path)
        }
        return paths
    }

    private static func appBundle(near zip: URL) -> URL? {
        let root = zip.deletingLastPathComponent()
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for case let url as URL in enumerator where url.lastPathComponent == "PAT.app" {
            return url
        }
        return nil
    }

    private static func requirementMatches(_ app: URL) -> Bool {
        if app.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL { return false }
        var owner: SecCode?
        guard SecCodeCopySelf([], &owner) == errSecSuccess, let owner else { return false }
        var staticOwner: SecStaticCode?
        guard SecCodeCopyStaticCode(owner, [], &staticOwner) == errSecSuccess, let staticOwner else { return false }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticOwner, [], &requirement) == errSecSuccess, let requirement else {
            return false
        }
        var candidate: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &candidate) == errSecSuccess, let candidate else {
            return false
        }
        return SecStaticCodeCheckValidity(candidate, [], requirement) == errSecSuccess
    }

    static func sha256(from item: SUAppcastItem) -> String? {
        if let notes = item.itemDescription {
            for line in notes.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().hasPrefix("sha256:") {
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
            if cleaned.count == 64, cleaned.allSatisfy(\.isHexDigit) { return cleaned }
        }
        if let dictionary = value as? [String: Any] {
            for (key, nested) in dictionary where key.lowercased().contains("sha256") {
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
    var onNotFound: (() -> Void)?
    var onError: ((Error) -> Void)?

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        _ = request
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

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        _ = downloadData
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        _ = error
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        _ = error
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

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        _ = expectedContentLength
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        _ = length
    }

    func showDownloadDidStartExtractingUpdate() {}

    func showExtractionReceivedProgress(_ progress: Double) {
        _ = progress
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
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
