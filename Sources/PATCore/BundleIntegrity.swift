import Foundation
#if os(macOS)
import Security
#endif

/// Confirms the running app still matches the certificate it was signed with.
public enum BundleIntegrity {
    /// SHA-1 of the PAT Development certificate leaf, without colons.
    public static let pinnedLeafSHA1 = "590E278B9B03E9E8B3859EF40C6E1659D1CFE1EF"

    public static func requirementText(leaf: String) -> String {
        "certificate leaf = H\"\(leaf.uppercased())\""
    }

    /// Unsigned is allowed only for a Debug build. A Release build that has no
    /// signature, or a signed bundle that misses the pinned leaf, stays locked.
    public static func allowsActions(isSigned: Bool, signatureMatches: Bool, allowUnsigned: Bool) -> Bool {
        if !isSigned { return allowUnsigned }
        return signatureMatches
    }

    #if os(macOS)
    public static func validationFlags() -> SecCSFlags {
        SecCSFlags(rawValue:
            SecCSFlags.RawValue(kSecCSStrictValidate)
                | SecCSFlags.RawValue(kSecCSCheckNestedCode)
                | SecCSFlags.RawValue(kSecCSCheckAllArchitectures)
        )
    }

    /// A signed bundle must match `pinnedLeaf` with strict nested validation.
    public static func currentBundleAllowsActions() -> Bool {
        let url = Bundle.main.bundleURL
        #if DEBUG
        let allowUnsigned = true
        #else
        let allowUnsigned = false
        #endif
        let signed = isSigned(url)
        let signatureMatches = signed && matches(bundle: url, pinnedLeaf: pinnedLeafSHA1)
        return allowsActions(isSigned: signed, signatureMatches: signatureMatches, allowUnsigned: allowUnsigned)
    }

    public static func isSigned(_ bundle: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
            return false
        }
        return SecStaticCodeCheckValidity(code, [], nil) != errSecCSUnsigned
    }

    public static func matches(bundle: URL, pinnedLeaf: String) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
            return false
        }
        var requirement: SecRequirement?
        let text = requirementText(leaf: pinnedLeaf) as CFString
        guard SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess, let requirement else {
            return false
        }
        return SecStaticCodeCheckValidity(code, validationFlags(), requirement) == errSecSuccess
    }
    #endif
}
