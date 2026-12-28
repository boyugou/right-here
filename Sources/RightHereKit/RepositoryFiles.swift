import Foundation
import RightHereCore

/// Reads what the repository actions need from the files of a repository, as `RepositoryReader` does with git: the store edition's sandbox can start no git
/// (docs/decisions/0055). Nothing is written, and nothing in a repository is run or followed out of it but the folder a linked worktree names.
public enum RepositoryFiles {
    /// The sandbox does not let the app read the repository: the person has to choose this folder once.
    public struct NeedsAccess: Error, Equatable {
        public let folder: URL
    }

    /// The state of each item that is in a repository, by the item's normalized URL, as the planner looks it up.
    public static func read(items: [URL], facts: any SystemFacts) throws -> [URL: RepositoryState] {
        var states: [URL: RepositoryState] = [:]
        var repositories: [URL: Result<Repository, Problem>] = [:]
        for item in items.map(\.lexicallyNormalized) {
            // A link is a file of the repository it is in, wherever it points.
            let isLink = PathHazard.isSymbolicLink(item.path)
            guard let root = facts.gitRoot(containing: isLink ? item.deletingLastPathComponent() : item) else { continue }
            let repository: Result<Repository, Problem>
            if let known = repositories[root] {
                repository = known
            } else {
                repository = try open(root)
                repositories[root] = repository
            }
            switch repository {
            case .failure(let problem):
                states[item] = RepositoryState(root: root, gitError: problem.words.map { .said($0) } ?? .failedSilently)
            case .success(let repository):
                guard let path = RepositoryReader.itemPath(of: item, facts: facts, inRepository: root) else {
                    states[item] = RepositoryState(root: root, gitError: .outside(item: item.path, root: root.path))
                    continue
                }
                var state = repository.state
                do {
                    let found = try repository.find(path)
                    state.itemPath = found?.path ?? path
                    state.kind = found?.kind
                    states[item] = state
                } catch {
                    states[item] = RepositoryState(root: root, gitError: .failedSilently)
                }
            }
        }
        return states
    }

    private struct Problem: Error {
        var words: String?
    }

    private struct Repository {
        var state: RepositoryState
        var objects: GitObjects
        var tree: String?
        var ignoresCase: Bool

        /// What the commit has at `path`, with the names as the commit holds them: the web page has those. Swift finds a name in either Unicode form. A disk that
        /// ignores case can show a name in another case than the commit's, and then only one name may match.
        func find(_ path: [String]) throws -> (kind: RepositoryState.Kind, path: [String])? {
            guard var tree else { return nil }
            var held: [String] = []
            var kind = RepositoryState.Kind.folder
            for name in path {
                guard kind == .folder, let entries = try RepositoryFiles.entries(ofTree: tree, objects) else { return nil }
                var matches = entries.filter { $0.name == name }
                if matches.count > 1 {
                    let precomposed = Array(name.precomposedStringWithCanonicalMapping.unicodeScalars)
                    matches = matches.filter { Array($0.name.unicodeScalars) == precomposed }
                }
                if matches.isEmpty, ignoresCase { matches = entries.filter { $0.name.lowercased() == name.lowercased() } }
                guard matches.count == 1, let match = matches.first else { return nil }
                held.append(match.name)
                tree = match.id
                kind = match.kind
            }
            return (kind, held)
        }
    }

    // MARK: The repository

    private static func open(_ root: URL) throws -> Result<Repository, Problem> {
        do {
            let git = try GitFolders(root)
            let settings = GitSettings(file: try git.text("config", in: git.common, of: root) ?? "")
            if let format = settings.last("extensions", nil, "refstorage"), format.lowercased() != "files" {
                return .failure(Problem(words: "its branches are stored as \"\(format.prefix(20))\", which Right Here for Finder cannot read"))
            }
            let idLength = settings.last("extensions", nil, "objectformat")?.lowercased() == "sha256" ? 32 : 20
            guard let head = try git.text("HEAD", in: git.own, of: root)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .failure(Problem()) }
            let refs = References(git: git, idLength: idLength)
            let branch = head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst("ref: refs/heads/".count)) : nil
            let commit = refs.commit(head)
            let objects = GitObjects(folder: git.common.appending(path: "objects"), idLength: idLength)

            let names = settings.subsections(of: "remote", having: "url").filter(GitSettings.isPlainRemoteName).sorted()
            let candidates = settings.remotes(for: branch, among: names)
            var tree: String?
            var chosen = candidates.first
            var pushed = false
            if let commit {
                guard let read = try self.commit(commit, objects) else { return .failure(Problem()) }
                tree = read.tree
                for name in candidates where try hasCommit(commit, of: read.date, among: refs.all(under: "refs/remotes/\(name)/"), objects) {
                    chosen = name
                    pushed = true
                    break
                }
            }
            let url = chosen.flatMap { settings.all("remote", $0, "url").first }
            let pushURLs = chosen.map { settings.all("remote", $0, "pushurl") } ?? []
            let pushesElsewhere = url.map { url in !pushURLs.isEmpty && !pushURLs.contains { RepositoryLink.sameRepository($0, url) } } ?? false
            let state = RepositoryState(root: root, remoteName: chosen, remoteNames: names, remoteURL: url, commit: commit, isPushed: pushed, pushesElsewhere: pushesElsewhere)
            return .success(Repository(state: state, objects: objects, tree: tree, ignoresCase: settings.ignoresCase))
        } catch is GitObjects.Damaged {
            return .failure(Problem())
        }
    }

    /// Where git keeps its files: `.git`, or for a linked worktree and a submodule the folder that a file of this name says. A linked worktree has its own `HEAD`
    /// there and shares the rest.
    private struct GitFolders {
        let own: URL
        let common: URL

        init(_ root: URL) throws {
            let marker = root.appending(path: ".git")
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: marker.path, isDirectory: &isFolder) else { throw GitObjects.Damaged() }
            let own: URL
            if isFolder.boolValue {
                own = marker
            } else {
                let text = try Self.read(marker, asking: root) ?? ""
                guard text.hasPrefix("gitdir:") else { throw GitObjects.Damaged() }
                let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                own = path.hasPrefix("/") ? URL(filePath: path) : root.appending(path: path).standardizedFileURL
            }
            // The repository that a worktree is linked to, which is the folder to choose when only the worktree may be read.
            let named = try Self.read(own.appending(path: "commondir"), asking: Self.repository(of: own))?.trimmingCharacters(in: .whitespacesAndNewlines)
            common = named.map { $0.hasPrefix("/") ? URL(filePath: $0) : own.appending(path: $0).standardizedFileURL } ?? own
            self.own = own
        }

        /// `/work/app/.git/worktrees/fix` belongs to `/work/app`.
        static func repository(of folder: URL) -> URL {
            var folder = folder
            while folder.lastPathComponent != ".git", folder.pathComponents.count > 1 { folder.deleteLastPathComponent() }
            return folder.pathComponents.count > 1 ? folder.deletingLastPathComponent() : folder
        }

        func text(_ name: String, in folder: URL, of root: URL) throws -> String? {
            try Self.read(folder.appending(path: name), asking: folder.path.hasPrefix(root.path + "/") ? root : Self.repository(of: folder))
        }

        /// `nil` when there is no such file. The packed names of a large repository's branches are some megabytes.
        static func read(_ file: URL, asking folder: URL) throws -> String? {
            do {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                guard let data = try handle.read(upToCount: 64 << 20) else { return "" }
                return String(decoding: data, as: UTF8.self)
            } catch {
                let reason = (error as NSError).underlyingErrors.first as NSError? ?? error as NSError
                if reason.domain == NSPOSIXErrorDomain, [Int(EPERM), Int(EACCES)].contains(reason.code) { throw NeedsAccess(folder: folder) }
                return nil
            }
        }
    }

    // MARK: Branches

    private struct References {
        let git: GitFolders
        let idLength: Int
        private let packed: [(name: String, id: String)]

        init(git: GitFolders, idLength: Int) {
            self.git = git
            self.idLength = idLength
            let text = (try? GitFolders.read(git.common.appending(path: "packed-refs"), asking: git.common)) ?? nil
            packed = (text ?? "").split(separator: "\n").compactMap { line in
                guard line.first != "#", line.first != "^", let space = line.firstIndex(of: " ") else { return nil }
                return (String(line[line.index(after: space)...]), String(line[..<space]))
            }
        }

        /// The commit a reference leads to: `ref: refs/heads/main`, or the commit itself.
        func commit(_ text: String) -> String? {
            var text = text
            for _ in 0..<5 {
                guard text.hasPrefix("ref: ") else { return isID(text) ? text : nil }
                let name = String(text.dropFirst("ref: ".count))
                guard name.hasPrefix("refs/"), !name.split(separator: "/").contains("..") else { return nil }
                guard let next = loose(name) ?? packed.last(where: { $0.name == name })?.id else { return nil }
                text = next
            }
            return nil
        }

        private func loose(_ name: String) -> String? {
            let text = (try? GitFolders.read(git.common.appending(path: name), asking: git.common)) ?? nil
            return text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }

        /// The commits of the references whose names start with `prefix`. A loose one counts more than a packed one of its name.
        func all(under prefix: String) -> Set<String> {
            var found: [String: String] = [:]
            for reference in packed where reference.name.hasPrefix(prefix) { found[reference.name] = reference.id }
            let names = FileManager.default.enumerator(atPath: git.common.appending(path: prefix).path)
            while let name = names?.nextObject() as? String {
                if let commit = loose(prefix + name).flatMap(commit) { found[prefix + name] = commit }
            }
            return Set(found.values.filter(isID))
        }

        private func isID(_ text: String) -> Bool { text.utf8.count == idLength * 2 && GitObjects.bytes(ofHex: text) != nil }
    }

    // MARK: Commits and trees

    private static func commit(_ id: String, _ objects: GitObjects) throws -> (tree: String, parents: [String], date: Int)? {
        guard let object = try objects.object(id) else { return nil }
        guard object.kind == .commit else { throw GitObjects.Damaged() }
        var tree: String?
        var parents: [String] = []
        var date = 0
        // The message follows an empty line, and it can say anything.
        for line in object.bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            guard !line.isEmpty else { break }
            let words = String(decoding: line, as: UTF8.self).split(separator: " ")
            switch words.first {
            case "tree" where words.count == 2: tree = String(words[1])
            case "parent" where words.count == 2: parents.append(String(words[1]))
            case "committer" where words.count > 2: date = Int(words[words.count - 2]) ?? 0
            default: continue
            }
        }
        guard let tree else { throw GitObjects.Damaged() }
        return (tree, parents, date)
    }

    /// A commit is older than those that follow it, but for the clocks of the machines they were made on.
    private static let clockSlack = 86_400
    private static let mostCommits = 50_000

    /// Whether one of the branches in `tips` contains the commit, which is most often where one of them is.
    private static func hasCommit(_ commit: String, of date: Int, among tips: Set<String>, _ objects: GitObjects) throws -> Bool {
        if tips.contains(commit) { return true }
        var seen = tips
        var next = Array(tips)
        while let id = next.popLast() {
            guard seen.count <= mostCommits else { return false }
            guard let read = try self.commit(id, objects), read.date >= date - clockSlack else { continue }
            for parent in read.parents where seen.insert(parent).inserted {
                if parent == commit { return true }
                next.append(parent)
            }
        }
        return false
    }

    /// `100644 name\0<id>`, one after another.
    private static func entries(ofTree id: String, _ objects: GitObjects) throws -> [(name: String, id: String, kind: RepositoryState.Kind)]? {
        guard let object = try objects.object(id) else { return nil }
        guard object.kind == .tree else { throw GitObjects.Damaged() }
        var entries: [(name: String, id: String, kind: RepositoryState.Kind)] = []
        var rest = object.bytes[...]
        while !rest.isEmpty {
            guard let space = rest.firstIndex(of: UInt8(ascii: " ")), let end = rest[space...].firstIndex(of: 0), rest.endIndex - end > objects.idLength else { throw GitObjects.Damaged() }
            let kind: RepositoryState.Kind = switch String(decoding: rest[..<space], as: UTF8.self) {
            case "40000": .folder
            case "160000": .submodule
            default: .file
            }
            let id = rest[(end + 1)...(end + objects.idLength)]
            entries.append((String(decoding: rest[(space + 1)..<end], as: UTF8.self), GitObjects.hex(id), kind))
            rest = rest[(end + 1 + objects.idLength)...]
        }
        return entries
    }
}
