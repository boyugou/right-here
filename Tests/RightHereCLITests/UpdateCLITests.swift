import Foundation
import RightHereCore
import Testing

/// `rh update` as a process. Under test it never asks GitHub, so what can be seen is how it says that, and what a click in Finder leaves alone.
@Suite("rh update")
struct UpdateCLITests {
    @Test func aFailureIsJSONForAScriptThatAskedForIt() throws {
        let rh = try RH(trialHome: true)
        defer { rh.cleanUp() }
        let result = try rh.run(["update", "--check", "--json"])
        #expect(result.status == 1)
        let answer = try #require(result.json as? [String: Any])
        #expect(answer["ok"] as? Bool == false)
        #expect((answer["error"] as? String)?.contains("GitHub") == true)
        #expect((answer["messages"] as? [[String: Any]])?.first?["code"] as? String == "update.errorUnreachable")
    }

    @Test func aFailureIsASentenceForAPerson() throws {
        let rh = try RH(trialHome: true)
        defer { rh.cleanUp() }
        let result = try rh.run(["update"])
        #expect(result.status == 1)
        #expect(result.standardError.contains("Right Here could not get the newest version from GitHub."))
        #expect(result.standardOutput.isEmpty)
    }

    /// A click that a person did not allow to look for updates leaves no record of a check, and one that is allowed takes the check that is due.
    @Test(arguments: [("", false), ("[updates]\ncheck = false\n", false), ("[updates]\ncheck = true\n", true)])
    func onlyAnAllowedClickTakesTheDailyCheck(config: String, asks: Bool) throws {
        let rh = try RH(config: "[new_file]\nthen = \"nothing\"\n" + config)
        defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("somewhere")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let record = rh.configDirectory.appendingPathComponent("update.json").path
        // A run of a terminal asks nothing, whatever the setting.
        #expect(try rh.run(["run", "new-file.txt", "--container", folder.path]).status == 0)
        #expect(!FileManager.default.fileExists(atPath: record))
        #expect(try rh.run(["run", "new-file.txt", "--container", folder.path, "--alert"]).status == 0)
        #expect(FileManager.default.fileExists(atPath: record) == asks)
    }
}
