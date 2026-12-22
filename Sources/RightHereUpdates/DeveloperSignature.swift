import Foundation
import RightHereCore
import Security

/// Decides whether a downloaded disk image, and the app in it, may take the place of the running app.
public protocol UpdateVerifier: Sendable {
    func verifyImage(_ file: URL) throws
    func verifyApp(_ bundle: URL) throws
}

/// The developer who signed the code that runs now. An update has to be signed with a Developer ID of the same team and notarized by Apple.
///
/// The team is read from the signature of this process, so no identifier of the developer is written in the source, and a build that somebody else signs accepts that
/// person's updates only. A build with no such signature (ad hoc, a development certificate) has none and installs no update.
public struct DeveloperSignature: UpdateVerifier, Equatable {
    let team: String

    init?(team: String) {
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isUppercase) }) else { return nil }
        self.team = team
    }

    /// The signature of this process, when it is valid and a Developer ID.
    public static func ofThisProcess() -> DeveloperSignature? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, let requirement = requirement(developerID),
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let team = (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String else { return nil }
        return DeveloperSignature(team: team)
    }

    /// Signed with a Developer ID Application certificate: what Apple writes in the designated requirement of such an app.
    static let developerID = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"

    var imageRequirement: String { "\(Self.developerID) and certificate leaf[subject.OU] = \"\(team)\" and notarized" }
    var appRequirement: String { "identifier \"\(AppIdentity.hostBundleID)\" and \(imageRequirement)" }

    private static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess ? requirement : nil
    }

    public func verifyImage(_ file: URL) throws {
        try check(file, against: imageRequirement, flags: kSecCSStrictValidate)
    }

    /// Every file of the bundle and every program nested in it, and no link that leads out of it.
    public func verifyApp(_ bundle: URL) throws {
        try check(bundle, against: appRequirement,
                  flags: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSRestrictSymlinks | kSecCSRestrictToAppLike)
    }

    private func check(_ file: URL, against text: String, flags: UInt32) throws {
        var code: SecStaticCode?
        guard let requirement = Self.requirement(text), SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: flags), requirement) == errSecSuccess else { throw UpdateError.untrusted }
    }
}
