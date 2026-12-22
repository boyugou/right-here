import Foundation
import RightHereCore
import RightHereKit
@testable import RightHereUpdates
import Synchronization
import Testing

@Suite("Installing an update")
struct UpdateInstallerTests {
    private let release = AppRelease(version: "1.5.0", size: 5)

    /// An installer over a made-up Mac whose disk image holds `offered`.
    private func installer(_ fixture: UpdateFixture, offered: String = "1.5.0", identifier: String = AppIdentity.hostBundleID, minimumSystem: String = "15.0",
                           source: FakeSource = FakeSource(), verifier: (any UpdateVerifier)? = FakeVerifier(), images: FakeImages? = nil, environment: [String: String] = [:]) throws -> UpdateInstaller {
        let contents = fixture.folder.appendingPathComponent("image-contents")
        if !FileManager.default.fileExists(atPath: contents.path) {
            try UpdateFixture.makeApp(at: contents.appendingPathComponent("Right Here.app"), version: offered, identifier: identifier, minimumSystem: minimumSystem)
        }
        return UpdateInstaller(app: fixture.app, source: source, verifier: verifier, runner: images ?? FakeImages(contents: contents), lockFile: fixture.lockFile,
                               system: AppVersion("26.1"), environment: environment)
    }

    private func refusal(_ fixture: UpdateFixture, _ installer: UpdateInstaller, _ release: AppRelease? = nil, over running: String = "1.4.6") async -> UpdateError? {
        do {
            try await installer.install(release ?? self.release, over: running)
            return nil
        } catch {
            return error as? UpdateError
        }
    }

    @Test func aReleaseTakesThePlaceOfTheAppAndLeavesNothingBesideIt() async throws {
        let fixture = try UpdateFixture()
        let verifier = FakeVerifier()
        let phases = Mutex<[UpdateInstaller.Phase]>([])
        try await installer(fixture, verifier: verifier).install(release, over: "1.4.6") { phase in phases.withLock { $0.append(phase) } }
        #expect(fixture.installedVersion == "1.5.0")
        #expect(fixture.besideTheApp == ["Right Here.app"])
        #expect(phases.withLock { $0 } == [.downloading(0), .downloading(0.5), .installing])
        // The copy that is put in place is what was checked, not the app in the image, and what is in place is checked again.
        #expect(verifier.images == 1)
        #expect(verifier.apps.count == 2)
        #expect(verifier.apps.first?.contains("/image/") == false)
        #expect(verifier.apps.last == fixture.app.path)
    }

    @Test func anImageOfAnotherSignerIsNotOpened() async throws {
        let fixture = try UpdateFixture()
        let images = FakeImages(contents: fixture.folder)
        #expect(await refusal(fixture, try installer(fixture, verifier: FakeVerifier(refusesImage: true), images: images)) == .untrusted)
        #expect(images.commands.isEmpty)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func anAppOfAnotherSignerIsNotPutInPlace() async throws {
        let fixture = try UpdateFixture()
        let verifier = FakeVerifier(refusesApp: [1])
        #expect(await refusal(fixture, try installer(fixture, verifier: verifier)) == .untrusted)
        #expect(verifier.apps.count == 1)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func theOldAppComesBackWhenWhatIsInPlaceDoesNotPass() async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, verifier: FakeVerifier(refusesApp: [2]))) == .untrusted)
        #expect(fixture.installedVersion == "1.4.6")
        #expect(fixture.besideTheApp == ["Right Here.app"])
    }

    @Test func aBuildWithoutADeveloperInstallsNothing() async throws {
        let fixture = try UpdateFixture()
        let installer = try installer(fixture, verifier: nil)
        #expect(!installer.canInstall)
        #expect(await refusal(fixture, installer) == .notReplaceable)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test(arguments: ["1.4.6", "1.4.5", "0.9.9"]) func anOlderOrTheSameVersionIsNotInstalled(version: String) async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, offered: version), AppRelease(version: version, size: 5)) == .untrusted)
        #expect(fixture.installedVersion == "1.4.6")
    }

    /// An old release that is signed as well would otherwise pass for the new one.
    @Test func anImageThatHoldsAnotherVersionThanItsNameSaysIsRefused() async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, offered: "1.3.0")) == .untrusted)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func anotherAppOfTheDeveloperIsRefused() async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, identifier: "com.boyugou.another")) == .untrusted)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func aLinkInTheImageIsNotPutInPlace() async throws {
        let fixture = try UpdateFixture()
        let contents = fixture.folder.appendingPathComponent("image-contents")
        let elsewhere = fixture.folder.appendingPathComponent("elsewhere/Right Here.app")
        try UpdateFixture.makeApp(at: elsewhere, version: "1.5.0")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: contents.appendingPathComponent("Right Here.app"), withDestinationURL: elsewhere)
        let verifier = FakeVerifier()
        #expect(await refusal(fixture, try installer(fixture, verifier: verifier)) == .untrusted)
        #expect(verifier.apps.isEmpty)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func aFileOfAnotherSizeIsNotLookedAt() async throws {
        let fixture = try UpdateFixture()
        let verifier = FakeVerifier()
        #expect(await refusal(fixture, try installer(fixture, source: FakeSource(image: Data("imag".utf8)), verifier: verifier)) == .incomplete)
        #expect(verifier.images == 0)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func aReleaseForANewerSystemIsNotDownloaded() async throws {
        let fixture = try UpdateFixture()
        let release = AppRelease(version: "1.5.0", minimumSystem: AppVersion("27.0"), size: 5)
        #expect(await refusal(fixture, try installer(fixture, source: FakeSource(error: .unreachable)), release) == .needsSystem(version: "1.5.0", system: "27.0"))
        #expect(fixture.installedVersion == "1.4.6")
    }

    /// The release need not say it: the app itself does.
    @Test func anAppForANewerSystemIsNotPutInPlace() async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, minimumSystem: "27.0")) == .needsSystem(version: "1.5.0", system: "27.0"))
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func anImageThatDoesNotOpenLeavesTheAppAlone() async throws {
        let fixture = try UpdateFixture()
        #expect(await refusal(fixture, try installer(fixture, images: FakeImages(contents: fixture.folder, attachStatus: 1))) == .incomplete)
        #expect(fixture.installedVersion == "1.4.6")
    }

    /// macOS 27 says that `hdiutil` goes: an installed copy still opens the image of the version that would teach it another command.
    @Test func anImageIsOpenedWithoutHdiutil() async throws {
        let fixture = try UpdateFixture()
        let contents = fixture.folder.appendingPathComponent("image-contents")
        try UpdateFixture.makeApp(at: contents.appendingPathComponent("Right Here.app"), version: "1.5.0")
        let images = FakeImages(contents: contents, onlyDiskutil: true)
        #expect(await refusal(fixture, try installer(fixture, images: images)) == nil)
        #expect(fixture.installedVersion == "1.5.0")
        #expect(images.commands.map { $0.first } == ["image", "eject"])
    }

    @Test func anAppInAFolderThatCannotBeWrittenToIsLeftAlone() async throws {
        let fixture = try UpdateFixture()
        let parent = fixture.app.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent) }
        let installer = try installer(fixture)
        #expect(!installer.canInstall)
        #expect(await refusal(fixture, installer) == .notReplaceable)
        #expect(fixture.installedVersion == "1.4.6")
    }

    @Test func oneInstallationRunsAtATime() async throws {
        let fixture = try UpdateFixture()
        let lock = try FileLock.acquireNow(fixture.lockFile, timeout: .zero)
        #expect(await refusal(fixture, try installer(fixture)) == .busy)
        lock.release()
        #expect(await refusal(fixture, try installer(fixture)) == nil)
        #expect(fixture.installedVersion == "1.5.0")
    }

    @Test func aProcessUnderTestReplacesNoApp() async throws {
        let fixture = try UpdateFixture()
        await #expect(throws: RealHomeGuard.Refusal.self) {
            try await installer(fixture, environment: ["RH_NO_UI": "1", "RH_HOME": fixture.folder.path]).install(release, over: "1.4.6")
        }
        #expect(fixture.installedVersion == "1.4.6")
    }

    /// The real `hdiutil`, with an image made here: attached out of sight, read, and let go again.
    @Test func aRealImageIsOpenedAndLetGo() async throws {
        let fixture = try UpdateFixture()
        let contents = fixture.folder.appendingPathComponent("image-contents")
        try UpdateFixture.makeApp(at: contents.appendingPathComponent("Right Here.app"), version: "1.5.0")
        let image = fixture.folder.appendingPathComponent("made.dmg")
        let made = try await LiveProcessRunner(environment: [:]).run(ProcessStep(executable: "/usr/bin/hdiutil",
                                                                                 arguments: ["create", "-quiet", "-srcfolder", contents.path, "-volname", "Right Here", "-format", "UDZO", image.path]))
        try #require(made.status == 0)
        let data = try Data(contentsOf: image)
        let installer = UpdateInstaller(app: fixture.app, source: FakeSource(image: data), verifier: FakeVerifier(), runner: LiveProcessRunner(environment: [:]), lockFile: fixture.lockFile,
                                        system: AppVersion("26.1"), environment: [:])
        #expect(await refusal(fixture, installer, AppRelease(version: "1.5.0", size: data.count)) == nil)
        #expect(fixture.installedVersion == "1.5.0")
        let attached = try await LiveProcessRunner(environment: [:]).run(ProcessStep(executable: "/sbin/mount", arguments: []))
        #expect(!attached.standardOutput.contains(fixture.app.deletingLastPathComponent().path))
        #expect(!attached.standardOutput.contains("/image (apfs, local, nodev, nosuid, read-only"))
    }
}
