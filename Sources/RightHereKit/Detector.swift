import Foundation
import RightHereCore

/// What the person's login shell says about their environment, which is what a new terminal window sees: which of some
/// commands it finds, and its `PATH`.
public struct LoginShellFacts: Sendable, Equatable {
    /// The commands it was asked about.
    public var asked: Set<String>
    /// The commands it resolved, among those it was asked about.
    public var found: Set<String>
    /// What `command -v` said of each command it resolved: a path, the definition of an alias (`alias claude='claude --flag'`; fish's and nushell's: `alias claude=claude
    /// --flag`) or the name of a function.
    public var locations: [String: String]
    /// The folders of its `PATH`, in order; `nil` when it was not asked, or did not answer.
    public var path: [String]?
    /// Whether the shell ran the script to its end. A startup file that exits, or a shell that takes longer than the limit, leaves this `false`, and what it found is then
    /// what it did not say, and not what is not there.
    public var answered: Bool

    public init(asked: Set<String> = [], found: Set<String> = [], locations: [String: String] = [:], path: [String]? = nil, answered: Bool = false) {
        self.asked = asked
        self.found = found
        self.locations = locations
        self.path = path
        self.answered = answered
    }
}

/// Finds what is installed: terminals and editors through LaunchServices, agent commands through
/// the user's own login shell, so version-manager paths and aliases count.
public struct Detector: Sendable {
    private let facts: any SystemFacts
    private let runner: any ProcessRunner

    public init(facts: any SystemFacts = LiveSystemFacts(), runner: any ProcessRunner = LiveProcessRunner()) {
        self.facts = facts
        self.runner = runner
    }

    public func detect() async -> DetectedEnvironment {
        await look().environment
    }

    /// What `detect` finds, and whether the login shell answered: an agent that was not found because the shell said nothing is not an agent that is not installed.
    public func look() async -> (environment: DetectedEnvironment, shellAnswered: Bool) {
        let defaults = DefaultApps(config: .default, facts: facts)
        let terminal = try? defaults.resolve(role: .terminal, configured: nil)
        let editor = try? defaults.resolve(role: .editor, configured: nil)
        let shell = await probe(commands: KnownAgents.all.map(\.executable))
        let agents = KnownAgents.all.filter { shell.found.contains($0.executable) }.map(\.id)
        return (DetectedEnvironment(terminal: terminal?.id, editor: editor?.id, agents: agents), shell.answered)
    }

    /// The subset of `commands` that the login shell can resolve. The names travel as arguments of the
    /// script (`$@` or `$argv`), never as part of its text, so a command from the config cannot be read
    /// as shell syntax.
    public func commandsFound(_ commands: [String]) async -> Set<String> {
        await probe(commands: commands).found
    }

    /// What the login shell says, in one start of it: which of `commands` it resolves and, with `wantPath`, its `PATH`. A
    /// graphical app has the `PATH` launchd gives it (`/usr/bin:/bin:/usr/sbin:/sbin`), and so has a program an AI assistant
    /// starts, so neither can tell whether a folder is on the `PATH` of a new terminal window; the shell can.
    public func probe(commands asked: [String], wantPath: Bool = false) async -> LoginShellFacts {
        // fish has no `$0` slot, so the names follow `-c <script>` and one that starts with a dash would be read as fish's own option (`--init-command=…` runs
        // code). No program is called that, so such a name is not asked about, in either shell.
        let commands = asked.filter { !$0.hasPrefix("-") }
        guard !commands.isEmpty || wantPath else { return LoginShellFacts() }
        // A command written as `~/…` is typed as it is, and the shell expands the tilde of an unquoted word; the name travels quoted (`"$n"`), which would
        // not, so it is asked about as the typed line finds it, and answered under the name the config gives.
        var written: [String: String] = [:]
        let sent = commands.map { name -> String in
            guard name == "~" || name.hasPrefix("~/") else { return name }
            let expanded = facts.homeDirectory.path + name.dropFirst()
            written[expanded] = name
            return expanded
        }
        // The line that carries the PATH starts with two control characters that no command name and no startup message has, so
        // nothing a command is called can pass for it. The names never become part of the script.
        let script: String
        switch facts.shellFlavor {
        // Every line starts with a line feed of its own: a startup file that printed a word without ending the line would otherwise be glued to the first of them.
        // Each name it resolves comes back with what `command -v` says of it, after a control character that no name has.
        case .posix:
            script = "for n in \"$@\"; do p=$(command -v -- \"$n\" 2>/dev/null) && printf '\\n%s\\001%s\\n' \"$n\" \"$p\"; done"
                + (wantPath ? "; printf '\\n\\001rh-path\\001%s\\n' \"$PATH\"" : "") + "; printf '\\n\\001rh-done\\001\\n'"
        case .fish:
            // fish's `command -v` passes over a function, which fish runs before the program, and fish's `alias` makes one (measured with fish 4.9: the alias
            // ran with its flag while `command -v` gave the program's path). A function is found, as zsh's `command -v` finds one, by its name; one that
            // `alias` made, by its definition, which is its description (`alias claude=claude --flag`), so its flags can be read as an alias line's are.
            script = "for n in $argv; if functions -q -- $n; set -l d (functions --details --verbose -- $n)[5]; "
                + "if string match -q -- 'alias *' \"$d\"; printf '\\n%s\\001%s\\n' $n \"$d\"; else; printf '\\n%s\\001%s\\n' $n $n; end; "
                + "else; set -l p (command -v -- $n 2>/dev/null); and printf '\\n%s\\001%s\\n' $n \"$p\"; end; end"
                + (wantPath ? "; printf '\\n\\001rh-path\\001%s\\n' (string join : $PATH)" : "") + "; printf '\\n\\001rh-done\\001\\n'"
        case .nushell:
            // Its `-c` passes no operands on, so the names come in the environment. `which` says what it runs for a name: a program with its path, an alias,
            // a command of nushell or of the person's own.
            script = "for n in ($env.\(Self.namesVariable) | split row (char us)) { let w = (which $n); if ($w | length) > 0 { let f = ($w | first); "
                + "let d = (if $f.type == 'alias' { $'alias ($n)=(scope aliases | where name == $n | get expansion | first)' } "
                + "else if $f.type == 'external' { $f.path } else { $n }); print $\"\\n($n)\\u{1}($d)\" } }"
                + (wantPath ? "; print $\"\\n\\u{1}rh-path\\u{1}([$env.PATH] | flatten | str join ':')\"" : "") + "; print \"\\n\\u{1}rh-done\\u{1}\""
        }
        // With `-c`, a POSIX shell takes the first operand as `$0`; fish has no such slot.
        let operands = switch facts.shellFlavor { case .posix: ["rh-detect"] + sent; case .fish: sent; case .nushell: [String]() }
        let environment = facts.shellFlavor == .nushell ? [Self.namesVariable: sent.joined(separator: "\u{1F}")] : [:]
        let result = try? await runner.run(ProcessStep(executable: facts.loginShell, arguments: ["-lic", script] + operands, environment: environment), timeout: .seconds(10))
        guard let output = result?.standardOutput else { return LoginShellFacts() }
        var shell = Self.parse(output)
        shell.found = Set(shell.found.map { written[$0] ?? $0 })
        shell.locations = Dictionary(shell.locations.map { (written[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        // What the startup files printed is in the output too: only a name that was asked about can be an answer.
        shell.found.formIntersection(commands)
        shell.locations = shell.locations.filter { commands.contains($0.key) }
        shell.asked = Set(asked)
        return shell
    }

    /// Carries the names to nushell, one unit separator between two.
    private static let namesVariable = "RH_NAMES"
    static let pathMarker = "\u{01}rh-path\u{01}"
    /// The last line of what the script prints: its absence says the shell did not get to the end.
    static let doneMarker = "\u{01}rh-done\u{01}"

    static func parse(_ output: String) -> LoginShellFacts {
        var found: Set<String> = []
        var locations: [String: String] = [:]
        var path: [String]?
        var answered = false
        // A startup file that ends its output with a carriage return glues it to the line feed that starts the next line, into one Character: every line break counts.
        for line in output.split(whereSeparator: \.isNewline) {
            if line == doneMarker {
                answered = true
            } else if line.hasPrefix(pathMarker) {
                path = line.dropFirst(pathMarker.count).split(separator: ":", omittingEmptySubsequences: true).map(String.init)
            } else if let separator = line.firstIndex(of: "\u{01}") {
                let name = String(line[..<separator])
                found.insert(name)
                let location = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
                if !location.isEmpty { locations[name] = location }
            }
            // A line without the separator is what a startup file printed, even when it is a name that was asked about.
        }
        return LoginShellFacts(found: found, locations: locations, path: path, answered: answered)
    }
}
