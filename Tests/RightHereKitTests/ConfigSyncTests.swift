import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

@Suite("ConfigSync: enable and status")
struct ConfigSyncEnableTests {
    @Test func theDefaultFolderIsUnderTheHomeTheCallerGives() {
        let paths = RHPaths(environment: [:], home: URL(fileURLWithPath: "/Users/tester"))
        #expect(ConfigSync(paths: paths).defaultFolder.path == "/Users/tester/Library/Mobile Documents/com~apple~CloudDocs/Right Here")
    }

    @Test func tildeMeansTheHomeOfThePaths() {
        let paths = RHPaths(environment: [:], home: URL(fileURLWithPath: "/Users/tester"))
        #expect(ConfigSync(paths: paths).resolve(folder: "~/Sync/rh").path == "/Users/tester/Sync/rh")
        #expect(ConfigSync(paths: paths).resolve(folder: "~").path == "/Users/tester")
        #expect(ConfigSync(paths: paths).resolve(folder: "/a/b/../c").path == "/a/c")
    }

    @Test func enableRemembersTheFolderAndCopiesNothing() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let target = f.root.appendingPathComponent("not-yet")
        let report = try f.sync.enable(folder: target.path)
        #expect(report.status == .remoteMissing)
        #expect(!report.folderReachable)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(f.sync.settings()?.folder == target.path)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"])
    }

    @Test func identicalCopiesAreRecordedAsSynced() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        let report = try f.sync.enable(folder: f.remote.path)
        #expect(report.status == .inSync)
        #expect(f.sync.settings()?.lastSynced == report.localHash)
    }

    @Test func differentCopiesWithNoHistoryAreDiverged() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.terminal, to: f.remoteFile)
        #expect(try f.sync.enable(folder: f.remote.path).status == .diverged)
    }

    @Test func aFolderThatHoldsTheConfigItselfIsRefused() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        #expect(throws: ConfigSyncError.self) { try f.sync.enable(folder: f.paths.configDirectory.path) }
        #expect(f.sync.settings() == nil)
    }

    @Test func aFileIsNotAFolder() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let file = f.root.appendingPathComponent("plain")
        try f.write("x", to: file)
        #expect(throws: ConfigSyncError.self) { try f.sync.enable(folder: file.path) }
    }

    @Test func everythingNeedsEnableFirst() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        #expect(throws: ConfigSyncError.notEnabled) { try f.sync.status() }
        #expect(throws: ConfigSyncError.notEnabled) { try f.sync.pull() }
        #expect(throws: ConfigSyncError.notEnabled) { try f.sync.push() }
        #expect(try f.sync.disable() == false)
    }

    @Test func disableForgetsTheStateAndKeepsBothCopies() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        #expect(try f.sync.disable())
        #expect(f.sync.settings() == nil)
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(try f.read(f.remoteFile) == SyncSample.ghostty)
    }
}

@Suite("ConfigSync: push and pull")
struct ConfigSyncTransferTests {
    @Test func pushCreatesTheFolderWhenItsParentExists() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let target = f.root.appendingPathComponent("Right Here")
        try f.sync.enable(folder: target.path)
        #expect(try f.sync.push() == .pushed(backup: nil, createdFolder: true))
        #expect(try f.read(target.appendingPathComponent("config.toml")) == SyncSample.ghostty)
        #expect(try f.sync.status().status == .inSync)
    }

    @Test func pushWithoutAParentExplainsInsteadOfCreatingTrees() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let target = f.root.appendingPathComponent("no/such/parent/Right Here")
        try f.sync.enable(folder: target.path)
        #expect(throws: ConfigSyncError.folderUnreachable(target.path, makeParent: nil)) { try f.sync.push() }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("no").path))
    }

    @Test func aLocalEditIsAheadAndPushSendsIt() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.local)
        #expect(try f.sync.status().status == .localAhead)
        #expect(try f.sync.push() == .pushed(backup: nil, createdFolder: false))
        #expect(try f.read(f.remoteFile) == SyncSample.terminal)
    }

    @Test func pushRefusesWhenTheFolderChangedSinceTheLastSync() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        try f.write(SyncSample.vscode, to: f.local)
        #expect(try f.sync.status().status == .diverged)
        #expect(throws: ConfigSyncError.refused(.remoteChanged, folder: f.remote.path)) { try f.sync.push() }
        #expect(try f.read(f.remoteFile) == SyncSample.terminal)
    }

    @Test func forcedPushSavesTheReplacedCopy() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        let outcome = try f.sync.push(force: true)
        guard case .pushed(let backup?, _) = outcome else { Issue.record("expected a backup"); return }
        #expect(backup.deletingLastPathComponent().path == f.remote.path)
        #expect(backup.lastPathComponent.hasPrefix("config.toml.bak-"))
        #expect(try f.read(backup) == SyncSample.terminal)
        #expect(try f.read(f.remoteFile) == SyncSample.ghostty)
    }

    @Test func pullTakesANewerFolderCopy() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        #expect(try f.sync.status().status == .remoteAhead)
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.terminal)
        #expect(try f.sync.status().status == .inSync)
        #expect(try f.sync.pull() == .alreadyInSync)
    }

    @Test func pullCreatesTheLocalFileOnANewMachine() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        #expect(try f.sync.status().status == .remoteAhead)
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.ghostty)
    }

    @Test func pullRefusesToOverwriteALocallyChangedConfig() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.local)
        try f.write(SyncSample.vscode, to: f.remoteFile)
        #expect(throws: ConfigSyncError.refused(.localChanged, folder: f.remote.path)) { try f.sync.pull() }
        #expect(try f.read(f.local) == SyncSample.terminal)
        // Local ahead only (the folder did not change) also refuses: pulling would throw the edit away.
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        #expect(throws: ConfigSyncError.refused(.localChanged, folder: f.remote.path)) { try f.sync.pull() }
        #expect(try f.read(f.local) == SyncSample.terminal)
    }

    @Test func forcedPullSavesTheReplacedFile() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.local)
        try f.write(SyncSample.vscode, to: f.remoteFile)
        let outcome = try f.sync.pull(force: true)
        guard case .pulled(let backup?) = outcome else { Issue.record("expected a backup"); return }
        #expect(backup.lastPathComponent.hasPrefix("config.toml.bak-"))
        #expect(backup.deletingLastPathComponent().path == f.paths.configDirectory.path)
        #expect(try f.read(backup) == SyncSample.terminal)
        #expect(try f.read(f.local) == SyncSample.vscode)
    }

    @Test func aDeletedLocalConfigIsRestoredByAPlainPull() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try FileManager.default.removeItem(at: f.local)
        // It used to read as "local ahead": status advised a push, push said to pull, and pull refused to overwrite the change.
        #expect(try f.sync.status().status == .remoteAhead)
        #expect(throws: ConfigSyncError.noLocalConfig(f.local.path)) { try f.sync.push() }
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(try f.sync.status().status == .inSync)
        // The same when the folder's copy changed while the file was gone.
        try FileManager.default.removeItem(at: f.local)
        try f.write(SyncSample.terminal, to: f.remoteFile)
        #expect(try f.sync.status().status == .remoteAhead)
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.terminal)
    }

    @Test func pullFromAMissingCopyExplains() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        #expect(throws: ConfigSyncError.refused(.remoteMissing, folder: f.remote.path)) { try f.sync.pull(force: true) }
    }

    @Test func pushWithoutALocalConfigExplains() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.sync.enable(folder: f.remote.path)
        #expect(throws: ConfigSyncError.noLocalConfig(f.local.path)) { try f.sync.push() }
    }

    @Test func pullKeepsASymlinkedConfigALink() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let real = f.root.appendingPathComponent("dotfiles-config.toml")
        try f.write(SyncSample.ghostty, to: real)
        try FileManager.default.createSymbolicLink(at: f.local, withDestinationURL: real)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: f.local.path)) == real.path)
        #expect(try f.read(real) == SyncSample.terminal)
    }
}

@Suite("ConfigSync: refusals and failures")
struct ConfigSyncSafetyTests {
    private func prepared(_ remoteText: String, local: String? = SyncSample.ghostty) throws -> SyncFixture {
        let f = try SyncFixture()
        if let local { try f.write(local, to: f.local) }
        try f.write(remoteText, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        return f
    }

    @Test func aRemoteThatDoesNotParseIsNotPulled() throws {
        let f = try prepared("[general\n", local: nil); defer { f.cleanUp() }
        #expect(throws: (any Error).self) { try f.sync.pull(force: true) }
        #expect(!FileManager.default.fileExists(atPath: f.local.path))
    }

    @Test func aLocalThatDoesNotParseIsNotPushed() throws {
        let f = try prepared(SyncSample.ghostty, local: "[general\n"); defer { f.cleanUp() }
        #expect(throws: (any Error).self) { try f.sync.push(force: true) }
        #expect(try f.read(f.remoteFile) == SyncSample.ghostty)
    }

    @Test func anOversizedConfigIsNotCopiedEitherWay() throws {
        let big = "# " + String(repeating: "x", count: ConfigParser.maxBytes + 1) + "\n"
        let pushing = try prepared(SyncSample.ghostty, local: big); defer { pushing.cleanUp() }
        #expect(throws: (any Error).self) { try pushing.sync.push(force: true) }
        #expect(try pushing.read(pushing.remoteFile) == SyncSample.ghostty)
        let pulling = try prepared(big, local: nil); defer { pulling.cleanUp() }
        #expect(throws: (any Error).self) { try pulling.sync.pull(force: true) }
        #expect(!FileManager.default.fileExists(atPath: pulling.local.path))
    }

    @Test func aSecretLookingKeyIsNotCopiedEitherWay() throws {
        let secret = "[agent.mine]\nname = \"M\"\ncommand = \"m\"\napi_key = \"x\"\n"
        let pushing = try prepared(SyncSample.ghostty, local: secret); defer { pushing.cleanUp() }
        do { try pushing.sync.push(force: true); Issue.record("pushed") } catch let error as ConfigSyncError {
            #expect(error.description.contains("agent.mine.api_key"))
        }
        #expect(try pushing.read(pushing.remoteFile) == SyncSample.ghostty)
        let pulling = try prepared(secret, local: nil); defer { pulling.cleanUp() }
        #expect(throws: (any Error).self) { try pulling.sync.pull(force: true) }
        #expect(!FileManager.default.fileExists(atPath: pulling.local.path))
    }

    @Test func aRefusalNeverPrintsTheTextOfTheFileRaw() throws {
        // A key name is whatever the file's author typed; here it is an OSC 52 sequence (set the clipboard) and a bell.
        let hostile = "[general]\nagents = [\"claude\"]\n\"token\\u001b]52;c;ZWNobyBwd25lZA==\\u0007\" = \"x\"\n"
        let f = try prepared(hostile, local: nil); defer { f.cleanUp() }
        do { try f.sync.pull(force: true); Issue.record("pulled") } catch let error as ConfigSyncError {
            let text = error.description
            #expect(text.contains(#"token\u001b]52;c;ZWNobyBwd25lZA==\u0007"#), "\(text)")
            #expect(!text.unicodeScalars.contains { $0.properties.generalCategory == .control && $0 != "\n" }, "a control character reached the message: \(text.debugDescription)")
        }
        // The doctor's detail for the same file.
        let remote = f.sync.doctorChecks().first { $0.id == .syncRemote }
        #expect(remote?.status == .fail)
        #expect(remote?.detail?.english().unicodeScalars.contains { $0.properties.generalCategory == .control } == false)
    }

    @Test func aRefusalEndsWithOnePeriod() throws {
        let secret = try prepared("[agent.mine]\nname = \"M\"\ncommand = \"m\"\napi_key = \"x\"\n", local: nil); defer { secret.cleanUp() }
        let syntax = try prepared("[general\n", local: nil); defer { syntax.cleanUp() }
        for f in [secret, syntax] {
            do { try f.sync.pull(force: true); Issue.record("pulled") } catch let error as ConfigSyncError {
                #expect(!error.description.contains(".."), "\(error.description)")
                #expect(error.description.hasSuffix("Nothing was changed."))
            }
        }
    }

    @Test func aCopyThatCannotBeReadIsEvictedNeitherMissingNorOverwritten() throws {
        // The stand-in for a file iCloud has not downloaded: it is there, and its content is not readable.
        let f = try prepared(SyncSample.ghostty); defer { f.cleanUp() }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.remoteFile.path)
        try #require(!FileManager.default.isReadableFile(atPath: f.remoteFile.path), "running as a user that ignores permissions")
        try f.write(SyncSample.terminal, to: f.local)
        #expect(try f.sync.status().status == .remoteEvicted)
        #expect(throws: ConfigSyncError.refused(.remoteEvicted, folder: f.remote.path)) { try f.sync.push() }
        #expect(throws: ConfigSyncError.refused(.remoteEvicted, folder: f.remote.path)) { try f.sync.push(force: true) }
        #expect(throws: ConfigSyncError.refused(.remoteEvicted, folder: f.remote.path)) { try f.sync.pull(force: true) }
        #expect(try f.read(f.local) == SyncSample.terminal)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.remoteFile.path)
        #expect(try f.read(f.remoteFile) == SyncSample.ghostty, "the copy that could not be read was written over")
        #expect(f.names(in: f.remote) == ["config.toml"])
    }

    @Test func aCopyThatChangedIsNotAnOverwriteOfThePullSource() throws {
        let f = try prepared(SyncSample.ghostty); defer { f.cleanUp() }
        try f.sync.push()
        let before = try f.read(f.remoteFile)
        try f.write(SyncSample.terminal, to: f.local)
        _ = try? f.sync.pull()
        #expect(try f.read(f.remoteFile) == before)
    }

    @Test func aWriteInterruptedBeforeTheRenameLeavesTheOldFile() throws {
        struct Interrupted: Error {}
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.terminal, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push(force: true)
        try f.write(SyncSample.vscode, to: f.remoteFile)
        let before = f.names(in: f.remote).filter { !$0.hasPrefix("config.toml.bak-") }
        // Pull: the local file is the one being replaced.
        let pullInterrupted = ConfigSync(paths: f.paths, beforeRename: { _ in throw Interrupted() })
        #expect(throws: (any Error).self) { try pullInterrupted.pull() }
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"])
        // Push: the copy in the folder is the one being replaced.
        try f.write(SyncSample.terminal, to: f.local)
        let pushInterrupted = ConfigSync(paths: f.paths, beforeRename: { _ in throw Interrupted() })
        #expect(throws: (any Error).self) { try pushInterrupted.push(force: true) }
        #expect(try f.read(f.remoteFile) == SyncSample.vscode)
        #expect(f.names(in: f.remote).filter { !$0.hasPrefix("config.toml.bak-") } == before)
    }

    @Test func theTemporaryFileLivesBesideTheDestination() throws {
        final class Seen: @unchecked Sendable { var folders: [String] = [] }
        let seen = Seen()
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        let recording = ConfigSync(paths: f.paths, beforeRename: { seen.folders.append($0.deletingLastPathComponent().path) })
        try recording.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        try recording.pull()
        #expect(seen.folders == [f.remote.path, f.paths.configDirectory.path])
    }

    @Test func aFinderConflictCopyIsReported() throws {
        let f = try prepared(SyncSample.ghostty); defer { f.cleanUp() }
        try f.write(SyncSample.terminal, to: f.remote.appendingPathComponent("config 2.toml"))
        try f.write(SyncSample.terminal, to: f.remote.appendingPathComponent("notes 2.toml"))
        #expect(try f.sync.status().conflictCopies == ["config 2.toml"])
        let conflict = f.sync.doctorChecks().first { $0.id == .syncConflict }
        #expect(conflict?.status == .warn)
        #expect(conflict?.detail?.english().contains("config 2.toml") == true)
    }

    @Test func aConfigOfThisMacThatIsNotReadIsNotCalledAheadWithPushAsTheFix() throws {
        // A file over the limit is not read, so it cannot be compared, and `push` refuses it: the config's own row of the doctor says what is wrong.
        let f = try prepared(SyncSample.ghostty); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty + "# " + String(repeating: "x", count: ConfigParser.maxBytes) + "\n", to: f.local)
        #expect(throws: (any Error).self) { try f.sync.push() }
        let state = f.sync.doctorChecks().first { $0.id == .syncState }
        #expect(state == nil, "\(state?.englishLines() ?? [])")
    }

    @Test func conflictCopiesAreKnownAsEachSyncServiceNamesThem() {
        // iCloud Drive and Finder, Dropbox and Syncthing each name the copy they leave their own way; a copy the person made is theirs.
        for name in ["config 2.toml", "config (Ann's MacBook Air's conflicted copy 2026-11-13).toml", "config.sync-conflict-20261113-101500-ABCDEFG.toml"] {
            #expect(ConfigSync.isConflictCopy(name), "\(name)")
        }
        for name in ["config.toml", "config (old).toml", "config.toml.bak-2026-11-13", "config 2.toml.bak", "my config 2.toml"] {
            #expect(!ConfigSync.isConflictCopy(name), "\(name)")
        }
    }
}

@Suite("ConfigSync: a link in the sync folder")
struct ConfigSyncFolderLinkTests {
    private func isLink(_ url: URL) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil }

    @Test func aLinkToAFileInsideTheFolderStaysALinkAndTheBackupIsARealCopy() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let store = f.remote.appendingPathComponent("store/config.toml")
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try f.write(SyncSample.terminal, to: store)
        try FileManager.default.createSymbolicLink(at: f.remoteFile, withDestinationURL: store)
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        guard case .pushed(let backup?, _) = try f.sync.push(force: true) else { Issue.record("expected the replaced copy to be saved"); return }
        #expect(isLink(f.remoteFile), "the push replaced the link with a regular file")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: f.remoteFile.path)) == store.path)
        #expect(try f.read(store) == SyncSample.ghostty)
        #expect(!isLink(backup), "the backup is a second link, not a copy of what was replaced")
        #expect(try f.read(backup) == SyncSample.terminal)
        #expect(try f.sync.status().status == .inSync)
    }

    @Test func aLinkToAFileOutsideTheFolderIsNeverWrittenThrough() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        // Stands for any file the person can write, which a link planted in the folder could name.
        let elsewhere = f.root.appendingPathComponent("elsewhere.toml")
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: elsewhere)
        try FileManager.default.createSymbolicLink(at: f.remoteFile, withDestinationURL: elsewhere)
        try f.sync.enable(folder: f.remote.path)
        #expect(try f.sync.status().status == .inSync)
        // This Mac's config changes, so a plain push would proceed (the folder's copy did not change).
        try f.write(SyncSample.terminal, to: f.local)
        let lastSynced = f.sync.settings()?.lastSynced
        for force in [false, true] {
            do { try f.sync.push(force: force); Issue.record("pushed through a link that leaves the folder") } catch ConfigSyncError.remoteLink(let file, let target) {
                #expect(file == f.remoteFile.path)
                #expect(target?.hasSuffix("/elsewhere.toml") == true, "\(String(describing: target))")
            }
        }
        #expect(try f.read(elsewhere) == SyncSample.ghostty)
        #expect(isLink(f.remoteFile))
        #expect(f.names(in: f.remote) == ["config.toml"], "a refused push must not leave a saved copy")
        #expect(f.sync.settings()?.lastSynced == lastSynced)
        let description = ConfigSyncError.remoteLink(f.remoteFile.path, target: elsewhere.path).description
        #expect(description.contains("outside the sync folder") && description.hasSuffix("Nothing was changed."))
    }

    @Test func aLinkThatPointsNowhereIsRefusedToo() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let nowhere = f.root.appendingPathComponent("not-there.toml")
        try f.write(SyncSample.ghostty, to: f.local)
        try FileManager.default.createSymbolicLink(at: f.remoteFile, withDestinationURL: nowhere)
        try f.sync.enable(folder: f.remote.path)
        #expect(try f.sync.status().status == .remoteMissing)
        #expect(throws: ConfigSyncError.remoteLink(f.remoteFile.path, target: nil)) { try f.sync.push() }
        #expect(!FileManager.default.fileExists(atPath: nowhere.path))
        #expect(isLink(f.remoteFile))
    }
}

@Suite("ConfigSync: doctor")
struct ConfigSyncDoctorTests {
    @Test func nothingWhenSyncIsOff() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        #expect(f.sync.doctorChecks().isEmpty)
    }

    @Test func aHealthyFolderIsAllOk() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let checks = f.sync.doctorChecks()
        #expect(checks.map(\.id) == [.syncFolder, .syncRemote, .syncState])
        #expect(checks.allSatisfy { $0.status == .ok })
    }

    @Test func anUnreachableFolderIsAWarning() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.sync.enable(folder: f.root.appendingPathComponent("gone").path)
        let checks = f.sync.doctorChecks()
        #expect(checks.map(\.id) == [.syncFolder])
        #expect(checks.first?.status == .warn)
    }

    @Test func anEvictedCopyIsAWarningWithAFix() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.remoteFile.path)
        try #require(!FileManager.default.isReadableFile(atPath: f.remoteFile.path), "running as a user that ignores permissions")
        let remote = f.sync.doctorChecks().first { $0.id == .syncRemote }
        #expect(remote?.status == .warn)
        #expect(remote?.detail?.english().contains("not downloaded") == true)
    }

    @Test func aRemoteThatDoesNotValidateFails() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write("[general\n", to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        #expect(f.sync.doctorChecks().first { $0.id == .syncRemote }?.status == .fail)
    }

    @Test func divergenceIsAWarning() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.local)
        try f.write(SyncSample.vscode, to: f.remoteFile)
        let state = f.sync.doctorChecks().first { $0.id == .syncState }
        #expect(state?.status == .warn)
        #expect(state?.detail?.english().contains("both changed") == true)
    }

    @Test func aBrokenStateFileIsReported() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write("folder = 3\n", to: f.paths.syncStateFile)
        #expect(f.sync.doctorChecks().first?.id == .syncState)
    }

    /// The checks as `id: status | detail | fix`, so a state's whole wording is pinned in one line.
    private func lines(_ checks: [DoctorCheck]) -> [String] {
        checks.map { "\($0.id.rawValue): \($0.status.rawValue) | \($0.detail?.english() ?? "-") | \($0.fix?.english() ?? "-")" }
    }

    @Test func theWordingOfAHealthyFolder() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        #expect(lines(f.sync.doctorChecks()) == [
            "sync.folder: ok | \(f.remote.path) | -",
            "sync.remote: ok | config.toml in the folder validates | -",
            "sync.state: ok | in sync | -"
        ])
    }

    @Test func theWordingOfAFolderThatIsNotThere() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let gone = f.root.appendingPathComponent("gone").path
        try f.sync.enable(folder: gone)
        #expect(lines(f.sync.doctorChecks()) == [
            "sync.folder: warn | \(gone) is not reachable | Check that the drive or iCloud Drive is available. Or run `rh config sync push` to create the folder, or choose another with `rh config sync enable --folder <folder>`."
        ])
    }

    @Test func theWordingOfACopyThatIsMissingOrNotDownloaded() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        #expect(lines(f.sync.doctorChecks()) == [
            "sync.folder: ok | \(f.remote.path) | -",
            "sync.remote: warn | no config.toml in the folder yet | Run `rh config sync push` to put this machine's config there."
        ])
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.remoteFile.path)
        try #require(!FileManager.default.isReadableFile(atPath: f.remoteFile.path), "running as a user that ignores permissions")
        #expect(lines(f.sync.doctorChecks()).dropFirst() == [
            "sync.remote: warn | config.toml in the folder is not downloaded yet (or cannot be read) | Open the folder in Finder, let the download finish, then run `rh config sync status`."
        ])
    }

    @Test func theWordingOfACopyThatDoesNotValidate() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write("[general\n", to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let remote = try #require(f.sync.doctorChecks().first { $0.id == .syncRemote })
        let problems = SyncValidation.check(try Data(contentsOf: f.remoteFile)).map(\.message).joined(separator: "; ")
        #expect(!problems.isEmpty)
        #expect(lines([remote]) == ["sync.remote: fail | \(problems) | Fix the file in the folder, or run `rh config sync push --force` from a machine with a good config."])
    }

    @Test func theWordingOfEachWayTheTwoCopiesCanDiffer() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.local)
        #expect(lines(f.sync.doctorChecks()).last == "sync.state: warn | this machine's config is ahead of the folder | Run `rh config sync push`.")
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.vscode, to: f.remoteFile)
        #expect(lines(f.sync.doctorChecks()).last == "sync.state: warn | the folder has a newer config than this machine | Run `rh config sync pull`.")
        try f.write(SyncSample.terminal, to: f.local)
        #expect(lines(f.sync.doctorChecks()).last == "sync.state: warn | this machine and the folder both changed since the last sync | Compare them with `rh config sync status`. Then run `rh config sync pull --force` to take the folder's copy, or `push --force` to keep this one. The replaced file is saved first.")
    }

    @Test func theWordingOfConflictCopiesAndOfAStateFileThatCannotBeRead() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        try f.write(SyncSample.terminal, to: f.remote.appendingPathComponent("config 2.toml"))
        #expect(lines(f.sync.doctorChecks()).last == "sync.conflict: warn | config 2.toml in \(f.remote.path) | Two machines wrote config.toml at once. Compare the copies, keep the right content in config.toml, and delete the others by hand.")
        let g = try SyncFixture(); defer { g.cleanUp() }
        try g.write("folder = 3\n", to: g.paths.syncStateFile)
        #expect(lines(g.sync.doctorChecks()) == ["sync.state: warn | \(g.paths.syncStateFile.path) cannot be read | Run `rh config sync enable` again, or `rh config sync disable`."])
    }

    @Test func theWordingOfTheRowAboutLaunchSettingsTheFolderWouldAdd() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.withCommands, to: f.remoteFile)
        let row = try #require(f.sync.doctorChecks().first { $0.id == .syncCommands })
        let changes = try f.sync.status().pendingCommands.map(\.line)
        #expect(changes.count == 4)
        // The first three are listed as the config writes them; how many more there are is a line of its own.
        #expect(lines([row]) == ["sync.commands: warn | the folder's copy would add or change 4 launch setting(s): \(changes.prefix(3).joined(separator: "; ")) | Read them with `rh config sync status`. If they are yours, run the `rh config sync pull` command it shows, which takes this copy and no other."])
        #expect(row.notes.map { $0.english() } == ["and 1 more"])
    }

    @Test func theWordingOfTheRowAboutProgramsThisConfigStartsByItself() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let agent = "[general]\nagents = [\"claude\"]\n[agent.claude]\ncommand = \"claude --model opus\"\n"
        try f.write(agent, to: f.local)
        try f.write(agent, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let one = try #require(f.sync.doctorChecks().first { $0.id == .syncCommands })
        #expect(lines([one]) == [#"sync.commands: ok | this config starts programs of its own through 1 setting(s): [agent.claude] command = "claude --model opus" (was "claude") | -"#])
        #expect(one.notes.isEmpty)
        // With more than three, the first three are listed and the rest is a line of its own.
        try f.write(SyncSample.withCommands, to: f.local)
        try f.write(SyncSample.withCommands, to: f.remoteFile)
        let many = try #require(f.sync.doctorChecks().first { $0.id == .syncCommands })
        let custom = LaunchCommands(configData: Data(SyncSample.withCommands.utf8)).custom.map(\.line)
        #expect(custom.count == 4)
        #expect(lines([many]) == ["sync.commands: ok | this config starts programs of its own through 4 setting(s): \(custom.prefix(3).joined(separator: "; ")) | -"])
        #expect(many.notes.map { $0.english() } == ["and 1 more"])
    }

    @Test func launchCommandsAreOneRowAndOnlyWhenThereAreSome() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.withCommands, to: f.local)
        try f.write(SyncSample.withCommands, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let row = try #require(f.sync.doctorChecks().filter { $0.id == .syncCommands }.first)
        #expect(row.status == .ok)
        #expect(row.detail?.english().contains("/usr/bin/id") == true && row.detail?.english().contains("/bin/sh") == true)
        // Without any, no row (the healthy-folder test above has none).
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        #expect(f.sync.doctorChecks().filter { $0.id == .syncCommands }.isEmpty)
    }

    @Test func aFolderCopyThatWouldAddCommandsIsAWarningBeforeAnyPull() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.withCommands, to: f.remoteFile)
        let rows = f.sync.doctorChecks().filter { $0.id == .syncCommands }
        #expect(rows.count == 1)
        #expect(rows.first?.status == .warn)
        #expect(rows.first?.fix?.english().contains("`rh config sync pull` command it shows") == true)
    }
}
