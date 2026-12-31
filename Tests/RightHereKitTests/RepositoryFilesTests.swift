import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

/// The store edition reads a repository's files itself. Whatever state the repository is in, it has to say what git says.
@Suite("git guard: reading a repository without git")
struct RepositoryFilesTests {
    private func write(_ text: String, to name: String, in folder: URL) throws {
        let file = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    private func commit(_ message: String, _ lab: GitTestRepository) throws {
        try lab.git(["add", "-A"])
        try lab.git(["commit", "-q", "-m", message])
    }

    /// A repository with some history whose `origin` has everything up to now.
    private func pushed(initial: [String] = []) throws -> GitTestRepository {
        let lab = try GitTestRepository()
        try lab.git(["init", "-q"] + initial)
        try write("one", to: "README.md", in: lab.repository)
        try commit("one", lab)
        let folders = (0..<40).map { "module-\($0)/source/file-\($0).txt" }
        for (number, name) in folders.enumerated() { try write("text \(number)", to: name, in: lab.repository) }
        try commit("many", lab)
        for number in 0..<12 {
            try write("change \(number)", to: folders[number], in: lab.repository)
            try commit("change \(number)", lab)
        }
        try lab.git(["remote", "add", "origin", "https://github.com/owner/app.git"])
        try lab.git(["update-ref", "refs/remotes/origin/main", "HEAD"])
        return lab
    }

    /// Both readers, which have to agree, and what they say of the first item.
    @discardableResult
    private func agree(_ names: [String], in folder: URL? = nil, _ lab: GitTestRepository, _ place: SourceLocation = #_sourceLocation) async throws -> RepositoryState {
        let root = folder ?? lab.repository
        let items = names.map { $0.isEmpty ? root : root.appendingPathComponent($0) }
        let facts = LiveSystemFacts()
        let git = try await RepositoryReader.read(items: items, facts: facts, runner: lab.runner, gitInstalled: true)
        let own = try RepositoryFiles.read(items: items, facts: facts)
        for item in items.map(\.lexicallyNormalized) {
            var (one, other) = (git[item], own[item])
            // The same folder, which git names as it is on the disk (`/private/var`).
            #expect(one?.root?.resolvingSymlinksInPath().path == other?.root?.resolvingSymlinksInPath().path, sourceLocation: place)
            one?.root = nil
            other?.root = nil
            #expect(one == other, "\(item.lastPathComponent)", sourceLocation: place)
            // Swift takes the two Unicode forms of a name for one, and the web page has only that of the commit.
            #expect(one?.itemPath.map { Array($0.unicodeScalars) } == other?.itemPath.map { Array($0.unicodeScalars) }, sourceLocation: place)
        }
        return try #require(own[items[0].lexicallyNormalized], sourceLocation: place)
    }

    private let some = ["", "README.md", "module-3", "module-3/source/file-3.txt", "module-39/source"]

    @Test(arguments: [[], ["--object-format=sha256"]]) func itSaysWhatGitSaysOfLooseAndOfPackedObjects(_ initial: [String]) async throws {
        let lab = try pushed(initial: initial)
        try write("new", to: "untracked.txt", in: lab.repository)
        let loose = try await agree(some + ["untracked.txt"], lab)
        #expect(loose.isPushed && loose.kind == .folder && loose.itemPath.isEmpty)
        // One pack, with trees stored as differences to others, and the branches in one file.
        try lab.git(["gc", "-q", "--aggressive", "--prune=now"])
        let objects = lab.repository.appendingPathComponent(".git/objects")
        #expect(try FileManager.default.contentsOfDirectory(atPath: objects.path).allSatisfy { $0.count != 2 })
        try #require(try lab.git(["verify-pack", "-v", ".git/objects/pack/" + (FileManager.default.contentsOfDirectory(atPath: objects.path + "/pack").first { $0.hasSuffix(".idx") } ?? "")])
            .contains("chain length = "))
        #expect(try await agree(some + ["untracked.txt"], lab) == loose)
    }

    @Test func aCommitIsPushedWhenABranchOfTheRemoteContainsIt() async throws {
        let lab = try pushed()
        // The remote went on.
        let here = try lab.git(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        for number in 0..<4 {
            try write("later \(number)", to: "later.txt", in: lab.repository)
            try commit("later", lab)
        }
        try lab.git(["update-ref", "refs/remotes/origin/feature/later", "HEAD"])
        try lab.git(["update-ref", "-d", "refs/remotes/origin/main"])
        try lab.git(["checkout", "-q", "--detach", here])
        #expect(try await agree(some, lab).isPushed)
        // A commit of one's own.
        try write("mine", to: "mine.txt", in: lab.repository)
        try commit("mine", lab)
        #expect(try await !agree(some + ["mine.txt"], lab).isPushed)
        // On a branch of a fork, where this one is pushed.
        try lab.git(["checkout", "-q", "-b", "mine"])
        try lab.git(["remote", "add", "me/fork", "git@github.com:me/app.git"])
        try lab.git(["config", "branch.mine.remote", "origin"])
        try lab.git(["config", "branch.mine.pushRemote", "me/fork"])
        try lab.git(["update-ref", "refs/remotes/me/fork/mine", "HEAD"])
        let forked = try await agree(some, lab)
        #expect(forked.isPushed && forked.remoteName == "me/fork")
        try lab.git(["pack-refs", "--all"])
        #expect(try await agree(some, lab) == forked)
        try lab.git(["config", "remote.me/fork.pushurl", "git@github.com:other/app.git"])
        #expect(try await agree(some, lab).pushesElsewhere)
    }

    @Test func namesAreThoseOfTheCommit() async throws {
        let lab = try pushed()
        try write("x", to: "\u{E9}t\u{E9}.md", in: lab.repository)
        try write("x", to: "Sources/Main.swift", in: lab.repository)
        try write("x", to: "R&D #3/a\"b.txt", in: lab.repository)
        try FileManager.default.createSymbolicLink(atPath: lab.repository.appendingPathComponent("alias").path, withDestinationPath: "Sources")
        try commit("names", lab)
        try lab.git(["update-ref", "refs/remotes/origin/main", "HEAD"])
        let names = ["\u{E9}t\u{E9}.md", "e\u{301}te\u{301}.md", "Sources/Main.swift", "R&D #3/a\"b.txt", "alias", "alias/Main.swift"]
        #expect(try await agree(names, lab).kind == .file)
        // The disk has another case than the commit, which git sees no change in.
        try FileManager.default.moveItem(at: lab.repository.appendingPathComponent("Sources"), to: lab.repository.appendingPathComponent("Sources-"))
        try FileManager.default.moveItem(at: lab.repository.appendingPathComponent("Sources-"), to: lab.repository.appendingPathComponent("sources"))
        #expect(try await agree(["sources/Main.swift", "sources"], lab).itemPath == ["Sources", "Main.swift"])
    }

    @Test func aRepositoryWithoutACommitOrARemoteIsReadToo() async throws {
        let lab = try GitTestRepository()
        try lab.git(["init", "-q"])
        #expect(try await agree([""], lab).commit == nil)
        try write("x", to: "a.txt", in: lab.repository)
        try commit("one", lab)
        let alone = try await agree(["a.txt", ""], lab)
        #expect(alone.remoteName == nil && alone.commit != nil && alone.kind == .file)
        try lab.git(["remote", "add", "one", "https://github.com/a/b"])
        try lab.git(["remote", "add", "two", "https://github.com/a/c"])
        #expect(try await agree(["a.txt"], lab).remoteNames == ["one", "two"])
    }

    @Test func aLinkedWorktreeAndASubmoduleAreReadWhereGitKeepsThem() async throws {
        let lab = try pushed()
        let worktree = lab.folder.appendingPathComponent("fix")
        try lab.git(["worktree", "add", "-q", "-b", "fix", worktree.path])
        try write("fix", to: "fix.txt", in: worktree)
        try lab.git(["add", "-A"], in: worktree)
        try lab.git(["commit", "-q", "-m", "fix"], in: worktree)
        let state = try await agree(["fix.txt", "", "README.md"], in: worktree, lab)
        #expect(!state.isPushed && state.kind == .file)
        try lab.git(["update-ref", "refs/remotes/origin/fix", "refs/heads/fix"])
        #expect(try await agree(["fix.txt"], in: worktree, lab).isPushed)

        let library = lab.folder.appendingPathComponent("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try lab.git(["init", "-q"], in: library)
        try write("x", to: "part.txt", in: library)
        try lab.git(["add", "-A"], in: library)
        try lab.git(["commit", "-q", "-m", "library"], in: library)
        try lab.git(["-c", "protocol.file.allow=always", "submodule", "--quiet", "add", library.path, "vendor/library"])
        try commit("submodule", lab)
        #expect(try await agree(["vendor"], lab).kind == .folder)
        #expect(try await agree(["part.txt"], in: lab.repository.appendingPathComponent("vendor/library"), lab).kind == .file)
    }

    @Test func aFolderThatMayNotBeReadIsNamedForThePersonToChoose() throws {
        let lab = try pushed()
        let git = lab.repository.appendingPathComponent(".git")
        let readable = try FileManager.default.attributesOfItem(atPath: git.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: git.appendingPathComponent("HEAD").path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: git.appendingPathComponent("config").path)
        defer { try? FileManager.default.setAttributes(readable, ofItemAtPath: git.path) }
        let refused = #expect(throws: RepositoryFiles.NeedsAccess.self) {
            try RepositoryFiles.read(items: [lab.repository.appendingPathComponent("README.md")], facts: LiveSystemFacts())
        }
        #expect(refused?.folder.path == lab.repository.path)
    }

    /// A repository can come from anyone. Whatever its files hold, reading it ends, with an answer or a refusal.
    @Test func damagedFilesAreRefusedAndNeverReadPastTheirEnd() throws {
        let lab = try pushed()
        try lab.git(["gc", "-q", "--aggressive", "--prune=now"])
        let folder = lab.repository.appendingPathComponent(".git/objects/pack")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".idx") || $0.hasSuffix(".pack") }.sorted()
        try #require(files.count == 2)
        let item = lab.repository.appendingPathComponent("module-3/source/file-3.txt")
        let good = try RepositoryFiles.read(items: [item], facts: LiveSystemFacts())[item]
        #expect(good?.kind == .file)
        var random = SystemRandomNumberGenerator()
        for name in files {
            let file = folder.appendingPathComponent(name)
            let original = try Data(contentsOf: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            for round in 0..<150 {
                var data = original
                if round.isMultiple(of: 3) {
                    data = data.prefix(Int.random(in: 0..<data.count, using: &random))
                } else {
                    for _ in 0..<(1 + round % 8) { data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
                }
                try data.write(to: file)
                _ = try RepositoryFiles.read(items: [item], facts: LiveSystemFacts())
            }
            try original.write(to: file)
        }
        #expect(try RepositoryFiles.read(items: [item], facts: LiveSystemFacts())[item] == good)
    }

    @Test func aRemoteNameIsOneLiteralPathUnderRemotes() {
        for name in ["me/fork", "long..name", "upstream-2"] {
            #expect(GitSettings.isPlainRemoteName(name))
        }
        for name in ["", "-a", "/outside", "..", "../heads", "origin/../other", "origin/..", "origin/*", "o?igin", "[a-z]", "fork\n"] {
            #expect(!GitSettings.isPlainRemoteName(name))
        }
    }

    @Test func unsupportedReferencesAreReportedInsteadOfTreatingTheBranchAsEmpty() throws {
        let lab = try pushed()
        try write("[extensions]\nrefStorage = reftable\n", to: ".git/config", in: lab.repository)
        let state = try #require(RepositoryFiles.read(items: [lab.repository], facts: LiveSystemFacts())[lab.repository])
        guard case .said(let message) = state.gitError else {
            Issue.record("Expected a specific refusal for reftable")
            return
        }
        #expect(message.contains("reftable"))
    }

    @Test func packedCopiesStayWithinBothTheBaseAndTheDeclaredResult() throws {
        let lab = try GitTestRepository()
        let pack = lab.folder.appending(path: "pack")
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        // One indexed object, an offset delta over the three bytes "abc". Use stored DEFLATE
        // blocks so only the exact copy instruction changes, independently of git's packing heuristics.
        func stored(_ bytes: [UInt8]) -> [UInt8] {
            let count = UInt8(bytes.count)
            var a = 1
            var b = 0
            for byte in bytes { a += Int(byte); b += a }
            let checksum = [b >> 8, b & 255, a >> 8, a & 255].map { UInt8($0) }
            return [0x78, 1, 1, count, 0, ~count, 255] + bytes + checksum
        }
        let base = [UInt8(0x23)] + stored(Array("abc".utf8))
        let header = Array("PACK".utf8) + [0, 0, 0, 2, 0, 0, 0, 2]
        var index = Data([255, 116, 79, 99, 0, 0, 0, 2])
        for _ in 0..<256 { index.append(contentsOf: [0, 0, 0, 1]) }
        index.append(Data(count: 27))
        index.append(UInt8(header.count + base.count))
        try index.write(to: pack.appending(path: "sample.idx"))
        func read(offset: UInt8, output: UInt8) throws -> [UInt8]? {
            // 0x91 supplies a one-byte source offset and a one-byte length (always two).
            let delta: [UInt8] = [0x65, UInt8(base.count)] + stored([3, output, 0x91, offset, 2])
            try Data(header + base + delta).write(to: pack.appending(path: "sample.pack"), options: .atomic)
            let objects = GitObjects(folder: lab.folder, idLength: 20)
            return try objects.object(String(repeating: "0", count: 40))?.bytes
        }
        #expect(try read(offset: 1, output: 2) == Array("bc".utf8))
        #expect(throws: GitObjects.Damaged.self) { try read(offset: 2, output: 2) }
        #expect(throws: GitObjects.Damaged.self) { try read(offset: 1, output: 3) }
        #expect(throws: GitObjects.Damaged.self) { try read(offset: 1, output: 1) }
    }

    @Test func aReferenceCannotLeaveTheRepository() throws {
        let lab = try pushed()
        // An invented ID also fails when the guard is gone, because the object is missing.
        // Use a real commit, first through a valid ref, then through the same bytes outside .git.
        let id = try lab.git(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        func readHead() throws -> RepositoryState {
            try #require(RepositoryFiles.read(items: [lab.repository], facts: LiveSystemFacts())[lab.repository])
        }
        #expect(try readHead().commit == id)
        try write(id, to: "secret", in: lab.folder)
        for name in ["refs/../../../secret", "../../secret"] {
            try write("ref: \(name)\n", to: ".git/HEAD", in: lab.repository)
            let state = try readHead()
            #expect(state.commit == nil && state.gitError == nil)
        }
    }

    @Test func theConfigIsReadAsGitReadsIt() throws {
        let lab = try GitTestRepository()
        try lab.git(["init", "-q"])
        try write("""
        [core]
        \tignorecase = true ; a comment
        [Remote "origin"] url = "https://github.com/o/r#1.git" # another
        [remote "a \\"b\\" \\\\c"]
        \tURL = one \\
        \ttwo
        \tpushurl
        [branch.Main]
        \tremote=  spaced  value\t
        [branch "Feature/X"]
        \tremote = "  kept  "x\\tq
        """, to: ".git/config", in: lab.repository)
        let listed = GitSettings(listed: try lab.git(["config", "--local", "--list", "-z"]))
        let read = GitSettings(file: try String(contentsOf: lab.repository.appendingPathComponent(".git/config"), encoding: .utf8))
        for (section, subsection, name) in [("core", nil, "ignorecase"), ("remote", "origin", "url"), ("remote", "a \"b\" \\c", "url"), ("remote", "a \"b\" \\c", "pushurl"),
                                            ("branch", "main", "remote"), ("branch", "Feature/X", "remote")] as [(String, String?, String)] {
            #expect(listed.all(section, subsection, name) == read.all(section, subsection, name), "\(section) \(subsection ?? "") \(name)")
        }
        #expect(read.last("remote", "origin", "url") == "https://github.com/o/r#1.git" && read.ignoresCase)
    }
}
