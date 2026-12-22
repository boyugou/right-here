import Foundation
import RightHereCore
@testable import RightHereUpdates
import Testing

/// The real check of macOS, on code that is not the developer's. What passes cannot be tested here, since no test has the developer's certificate: `docs/decisions/0043` has that measurement.
@Suite("Who signed an update")
struct DeveloperSignatureTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rh-signature-\(UUID().uuidString)")

    @Test func aBuildThatNoDeveloperSignedHasNoSignatureToCompareWith() {
        // The test runner is Apple's or ad hoc, never a Developer ID of ours.
        #expect(DeveloperSignature.ofThisProcess() == nil)
    }

    @Test(arguments: ["", "ABCDE1234", "ABCDE123456", "ABCDE\" or a", "abcde12345"]) func onlyATeamIdentifierBecomesPartOfTheRequirement(team: String) {
        #expect(DeveloperSignature(team: team) == nil)
    }

    @Test func theRequirementNamesTheAppTheTeamAndTheNotarization() throws {
        let signature = try #require(DeveloperSignature(team: "ABCDE12345"))
        #expect(signature.imageRequirement.contains("certificate leaf[subject.OU] = \"ABCDE12345\""))
        #expect(signature.imageRequirement.hasSuffix(" and notarized"))
        #expect(signature.appRequirement == "identifier \"com.boyugou.righthere\" and " + signature.imageRequirement)
    }

    @Test func anAppOfAppleAnUnsignedOneAndAnAdHocOneAreRefused() throws {
        let signature = try #require(DeveloperSignature(team: "ABCDE12345"))
        #expect(throws: UpdateError.untrusted) { try signature.verifyApp(URL(fileURLWithPath: "/System/Applications/TextEdit.app")) }
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("Right Here.app")
        try UpdateFixture.makeApp(at: app, version: "1.5.0")
        #expect(throws: UpdateError.untrusted) { try signature.verifyApp(app) }
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: app.appendingPathComponent("Contents/MacOS/Right Here"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run()
        sign.waitUntilExit()
        try #require(sign.terminationStatus == 0)
        #expect(throws: UpdateError.untrusted) { try signature.verifyApp(app) }
    }

    @Test func aFileThatIsNoImageIsRefused() throws {
        let signature = try #require(DeveloperSignature(team: "ABCDE12345"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("update.dmg")
        try Data("not an image".utf8).write(to: file)
        #expect(throws: UpdateError.untrusted) { try signature.verifyImage(file) }
        #expect(throws: UpdateError.untrusted) { try signature.verifyImage(folder.appendingPathComponent("nothing.dmg")) }
    }
}
