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

    #if os(macOS)
    public static func validationFlags() -> SecCSFlags {
        SecCSFlags(rawValue:
            SecCSFlags.RawValue(kSecCSStrictValidate)
                | SecCSFlags.RawValue(kSecCSCheckNestedCode)
                | SecCSFlags.RawValue(kSecCSCheckAllArchitectures)
        )
    }

    /// A signed bundle must match `pinnedLeaf` with strict nested validation.
    /// An unsigned development build is not the installed app, so actions stay available.
    public static func currentBundleAllowsActions() -> Bool {
        let url = Bundle.main.bundleURL
        guard isSigned(url) else { return true }
        return matches(bundle: url, pinnedLeaf: pinnedLeafSHA1)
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
