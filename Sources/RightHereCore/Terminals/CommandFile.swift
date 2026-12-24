import Foundation

/// A command line that is too long to type into a new terminal session (`TerminalSession.typedLineLimit`). It goes into a file that only the person's account can read, and what
/// is typed is `source <file>`, which sh, bash, zsh, ksh, fish, csh, tcsh and nushell know: the shell of the session runs the line itself, with the person's aliases, and
/// deletes the file first (docs/decisions/0053-a-command-too-long-to-type.md).
public enum CommandFile {
    static let prefix = "command-"

    /// A folder of its own among the caches, which no backup keeps.
    static func folder(facts: any SystemFacts) -> URL {
        facts.homeDirectory.appendingPathComponent("Library/Caches/" + AppIdentity.configDirectoryName, isDirectory: true)
    }

    /// The first free name. One that another run takes in the meantime is planned again, as a new file's is (`LiveExecutor.execute(_:replanning:)`).
    static func path(facts: any SystemFacts) -> String {
        let folder = folder(facts: facts)
        let free = (1...200).first { facts.itemState(folder.appendingPathComponent(prefix + String($0))) == .missing }
        return folder.appendingPathComponent(prefix + String(free ?? 1)).path
    }

    /// Whether a file of that folder is such a command.
    public static func isName(_ name: String) -> Bool {
        name.hasPrefix(prefix) && !name.dropFirst(prefix.count).isEmpty && name.dropFirst(prefix.count).allSatisfy { ("0"..."9").contains($0) }
    }
}

extension TerminalSession {
    /// What to type for `line` in a new session, and what has to be done before. A short line is typed as it is.
    static func typing(_ line: String, terminal: String, facts: any SystemFacts) throws -> (before: [Step], typed: String) {
        guard line.utf8.count > typedLineLimit else { return ([], line) }
        let path = CommandFile.path(facts: facts)
        guard let quoted = ShellQuoting.quoteTyped(path) else { throw PlanError.refused(.refusalTypesFolderBackslash(terminal, path)) }
        // By its full path, since `rm` can be an alias that asks. The shell has the file open, or has read it, when it goes away.
        let contents = "/bin/rm -f \(quoted)\n\(line)\n"
        return ([.createFile(CreateFileStep(path: path, contents: contents, forShell: true))], "source " + quoted)
    }
}
