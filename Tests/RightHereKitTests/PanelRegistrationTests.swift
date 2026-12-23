import Foundation
import Synchronization
import Testing
import RightHereCore
@testable import RightHereKit

/// What the registration of the action panel starts, on a made-up Mac: a temporary home, fake facts, a runner that only writes down what it is given.
@Suite("The action panel's registration")
struct PanelRegistrationTests {
    private final class Recorder: ProcessRunner, Sendable {
        private let steps = Mutex<[String]>([])
        let refuses: Bool
        init(refuses: Bool = false) { self.refuses = refuses }
        var said: [String] { steps.withLock { $0 } }
        func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult {
            steps.withLock { $0.append((step.executable as NSString).lastPathComponent + " " + step.arguments.joined(separator: " ")) }
            if refuses, step.executable.hasSuffix("lsregister") { return ProcessResult(status: 1, standardError: "lsregister: no\n") }
            return ProcessResult(status: 0)
        }
    }

    private struct Mac {
        let home: URL
        let app: URL
        var panel: String { HostApp.panelURL(in: app).path }

        init(hasPanel: Bool = true) throws {
            home = try makeTemporaryDirectory()
            app = home.appendingPathComponent("Applications/Right Here.app")
            try FileManager.default.createDirectory(at: hasPanel ? HostApp.panelURL(in: app) : app, withIntermediateDirectories: true)
        }

        func facts(registered: [String]) -> FakeSystemFacts {
            var facts = FakeSystemFacts(homeDirectory: home, directories: [home.path])
            facts.copies[AppIdentity.panelBundleID] = registered.map { AppCopy(path: $0, version: nil) }
            return facts
        }

        func step(_ runner: Recorder, registered: [String] = [], trial: Bool = false, app: URL?? = nil, dryRun: Bool = false, strict: Bool = false) async throws -> SetupStep? {
            let setup = SetupRunner(facts: facts(registered: registered), paths: RHPaths(environment: [:], home: home), runner: runner,
                                    rhPath: home.appendingPathComponent("tools/rh").path, app: app ?? self.app, trialHome: trial ? home : nil, settle: .zero)
            return try await setup.run(SetupRequest(pieces: [.panel], dryRun: dryRun, strict: strict)).step(.panel)
        }

        func doctor(registered: [String]) -> Doctor {
            let paths = RHPaths(environment: [:], home: home)
            return Doctor(facts: facts(registered: registered), paths: paths, loaded: ConfigStore.load(paths: paths), runner: Recorder(),
                          rhPath: app.appendingPathComponent("Contents/Helpers/rh").path)
        }
    }

    @Test func thePanelItselfIsRegisteredAndTheServicesAreReadAgain() async throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let runner = Recorder()
        #expect(try await mac.step(runner)?.outcome == .created)
        #expect(runner.said == ["lsregister -f \(mac.panel)", "pbs -update"])
    }

    @Test func oneThatIsKnownIsLeftAsItIs() async throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let runner = Recorder()
        #expect(try await mac.step(runner, registered: [mac.panel])?.outcome == .unchanged)
        #expect(runner.said.isEmpty)
    }

    @Test func thePanelOfAnotherCopyIsTakenOut() async throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let runner = Recorder()
        #expect(try await mac.step(runner, registered: ["/build/RightHerePanel.app", mac.panel], dryRun: true)?.outcome == .updated)
        #expect(runner.said.isEmpty)
        #expect(try await mac.step(runner, registered: ["/build/RightHerePanel.app", mac.panel])?.outcome == .updated)
        #expect(runner.said == ["lsregister -u /build/RightHerePanel.app", "lsregister -f \(mac.panel)", "pbs -update"])
        #expect(try await mac.step(Recorder(), registered: ["/build/RightHerePanel.app"])?.outcome == .created, "another copy is not this one")
        let two = try #require(mac.doctor(registered: ["/build/RightHerePanel.app", mac.panel]).panelCheck(key: "⇧⌘L"))
        #expect(two.status == .warn && two.fix == .doctorFixExtensionClean)
        #expect(two.detail == .doctorExtensionMultiple("2", "/build/RightHerePanel.app; \(mac.panel)"))
    }

    @Test func aTrialAndADryRunRegisterNothing() async throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let runner = Recorder()
        #expect(try await mac.step(runner, trial: true)?.outcome == .skipped)
        #expect(try await mac.step(runner, dryRun: true)?.outcome == .created)
        #expect(runner.said.isEmpty)
    }

    @Test func whatCannotBeDoneIsSaid() async throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let refused = try #require(try await mac.step(Recorder(refuses: true)))
        #expect(refused.outcome == .failed && refused.english().contains("lsregister: no"))
        let old = try Mac(hasPanel: false); defer { try? FileManager.default.removeItem(at: old.home) }
        #expect(try await old.step(Recorder())?.outcome == .failed)
        #expect(try await mac.step(Recorder(), app: .some(nil))?.outcome == .skipped)
        #expect(try await mac.step(Recorder(), app: .some(nil), strict: true)?.outcome == .failed)
    }

    @Test("A process that a test started changes no registration", arguments: [["RH_NO_UI": "1"], ["RH_NO_UI": "1", "RH_HOME": "/tmp/trial"]])
    func aTestChangesNothing(environment: [String: String]) async throws {
        let runner = Recorder()
        let registration = PanelRegistration(facts: FakeSystemFacts(), runner: runner, environment: environment)
        await #expect(throws: RealHomeGuard.Refusal(systemWide: true)) { try await registration.register(in: URL(fileURLWithPath: "/Applications/Right Here.app")) }
        await #expect(throws: RealHomeGuard.Refusal(systemWide: true)) { try await registration.unregister(path: "/Applications/Right Here.app/Contents/Helpers/RightHerePanel.app") }
        #expect(runner.said.isEmpty)
    }

    @Test func theDoctorSaysTheKeyOrWhatIsMissing() throws {
        let mac = try Mac(); defer { try? FileManager.default.removeItem(at: mac.home) }
        let ready = try #require(mac.doctor(registered: [mac.panel]).panelCheck(key: "⌃⌘R"))
        #expect(ready.status == .ok && ready.detail == .doctorPanelReady("⌃⌘R"))
        let off = try #require(mac.doctor(registered: [mac.panel]).panelCheck(key: nil))
        #expect(off.status == .ok && off.detail == .doctorPanelOff, "it is as the person wants it")
        let unknown = try #require(mac.doctor(registered: ["/build/RightHerePanel.app"]).panelCheck(key: "⇧⌘L"))
        #expect(unknown.status == .warn && unknown.detail == .doctorPanelNotRegistered && unknown.fix == .doctorFixRunSetup)
        let old = try Mac(hasPanel: false); defer { try? FileManager.default.removeItem(at: old.home) }
        #expect(old.doctor(registered: []).panelCheck(key: "⇧⌘L") == nil)
    }

    @Test("The key as macOS keeps it", arguments: [("@$l", "⇧⌘L"), ("@L", "⇧⌘L"), ("@^~$r", "⌃⌥⇧⌘R"), ("^ ", "⌃ "), ("@~5", "⌥⌘5"), ("", nil), ("l", nil),
                                                       ("\u{F708}", "F5"), ("@\u{F70F}", "⌘F12"), ("@~\u{F700}", "⌥⌘↑"), ("\u{F700}", nil)] as [(String, String?)])
    func keys(kept: String, shown: String?) {
        #expect(PanelKeyEquivalent.shown(kept) == shown)
        #expect(PanelKeyEquivalent.read([PanelKeyEquivalent.service: ["key_equivalent": kept]]) == shown)
    }

    /// The panel puts itself away when its own key is pressed again, also the key that the person chose.
    @Test func aKeyPressIsWrittenLikeTheKeyThatIsSet() {
        #expect(PanelKeyEquivalent.shown("L", control: false, option: false, shift: true, command: true) == PanelKeyEquivalent.read(nil))
        #expect(PanelKeyEquivalent.shown("r", control: true, option: true, shift: true, command: true) == PanelKeyEquivalent.shown("@^~$r"))
        #expect(PanelKeyEquivalent.shown("l", control: false, option: false, shift: false, command: false) == nil, "typing")
        #expect(PanelKeyEquivalent.shown("", control: false, option: false, shift: false, command: true) == nil)
    }

    @Test func withoutAChoiceOfThePersonItIsTheKeyOfTheApp() {
        #expect(PanelKeyEquivalent.service == "com.boyugou.righthere.Panel - Right Here… - showPanel")
        #expect(PanelKeyEquivalent.read(nil) == AppIdentity.panelKey)
        #expect(PanelKeyEquivalent.read(["another": ["key_equivalent": "@x"]]) == AppIdentity.panelKey)
        #expect(PanelKeyEquivalent.read([PanelKeyEquivalent.service: ["enabled_services_menu": true]]) == AppIdentity.panelKey)
        #expect(PanelKeyEquivalent.read([PanelKeyEquivalent.service: ["enabled_services_menu": false, "key_equivalent": "@$l"]]) == nil)
        #expect(PanelKeyEquivalent.read([PanelKeyEquivalent.service: ["presentation_modes": ["ContextMenu": 0, "ServicesMenu": 0]]]) == nil)
        #expect(PanelKeyEquivalent.read([PanelKeyEquivalent.service: ["presentation_modes": ["ContextMenu": 0, "ServicesMenu": 1]]]) == AppIdentity.panelKey)
    }
}
