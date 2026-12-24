import Foundation
import RightHereCore
import RightHereKit
import Testing
@testable import AppModel

@Suite("The setup window's model: the launch test")
@MainActor
struct SetupModelLaunchTestTests {
    /// A Mac with Ghostty chosen, whose launch test comes back with `outcome`. The probe takes a report in the log that is newer than its own start.
    private func tested(_ outcome: String) async throws -> Mac {
        let mac = try Mac()
        mac.runner.switchExtensionOn()
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        try FileManager.default.createDirectory(at: mac.paths.logDirectory, withIntermediateDirectories: true)
        let when = ISO8601DateFormatter().string(from: Date().addingTimeInterval(300))
        try "\(when) probe launch: {\"application\":\"Ghostty\",\"outcome\":\"\(outcome)\",\"detail\":\"no answer\"}\n".write(to: mac.paths.logFile, atomically: true, encoding: .utf8)
        await mac.model.testLaunch()
        return mac
    }

    private func row(_ mac: Mac) -> DoctorCheck? { mac.model.checks.first { $0.id == .finderLaunch } }

    @Test func aFailedTestGoesWhenAnotherTerminalIsChosen() async throws {
        let mac = try await tested("no-reply"); defer { mac.cleanUp() }
        #expect(row(mac)?.status == .fail)
        // The same terminal: the answer stays through a read of the state, which does not test.
        await mac.model.refresh()
        #expect(row(mac)?.status == .fail)
        // The advice is to choose another terminal. The answer is not about that one.
        await mac.model.setTerminal("terminal")
        #expect(mac.model.general?.usedTerminal == "terminal")
        #expect(row(mac) == nil)
        await mac.model.refresh()
        #expect(row(mac) == nil)
    }

    @Test func aTestIsNotKeptForATerminalThatWasChosenInTheFile() async throws {
        let mac = try await tested("ran"); defer { mac.cleanUp() }
        #expect(row(mac)?.status == .ok)
        try mac.writeConfig("[general]\nterminal = \"terminal\"\n")
        await mac.model.refresh()
        #expect(row(mac) == nil, "Terminal was not tested")
    }

    @Test func anotherSettingDoesNotForgetTheTest() async throws {
        let mac = try await tested("ran"); defer { mac.cleanUp() }
        await mac.model.setEditor("vscode")
        #expect(row(mac)?.status == .ok)
    }
}
