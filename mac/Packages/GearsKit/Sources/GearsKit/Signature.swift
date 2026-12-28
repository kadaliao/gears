import Foundation
import Security

/// Who signed an app. This, not the checksum, is what makes a download trustworthy.
public enum Signature {
    /// Kada Liao's Apple developer team. Built in on purpose: the catalog can't change it.
    public static let team = "HMDAVG9B8J"

    /// This app, signed with the team's Developer ID and notarized by Apple.
    static func requirement(bundleID: String) -> String {
        """
        identifier "\(bundleID)" and anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "\(team)" and notarized
        """
    }

    /// Checks every file in the bundle, every architecture and all nested code.
    public static func verify(_ app: URL, bundleID: String) throws {
        guard isPlain(bundleID) else { throw Problem.signature(bundleID) }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw Problem.signature(L("读不出签名", "no readable signature"))
        }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(self.requirement(bundleID: bundleID) as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { throw Problem.signature("requirement") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        let status = SecStaticCodeCheckValidity(code, flags, requirement)
        guard status == errSecSuccess else {
            if status == errSecCSReqFailed {
                throw Problem.signature(L("不是 Kada Liao 签名并经 Apple 公证的 \(bundleID)", "not \(bundleID) signed by Kada Liao and notarized by Apple"))
            }
            throw Problem.signature((SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)")
        }
    }

    /// Whether this process is a released Gears. A build from Xcode isn't, and never replaces itself.
    public static func isReleaseBuild(bundleID: String) -> Bool {
        var me: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecRequirementCreateWithString(self.requirement(bundleID: bundleID) as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return false }
        return SecCodeCheckValidity(me, [], requirement) == errSecSuccess
    }
}
