"""Mutants of the updates of the direct edition (docs/DESIGN.md, section 9, item 14)."""

INSTALLER = "Sources/RightHereUpdates/UpdateInstaller.swift"
SIGNATURE = "Sources/RightHereUpdates/DeveloperSignature.swift"
SOURCE = "Sources/RightHereUpdates/ReleaseSource.swift"
CHECKER = "Sources/RightHereUpdates/UpdateChecker.swift"
RELEASE = "Sources/RightHereCore/Updates/AppRelease.swift"
RECORD = "Sources/RightHereCore/Updates/UpdateRecord.swift"
STORE = "Sources/RightHereKit/UpdateRecordStore.swift"
MODEL = "Apps/RightHere/SetupModel+Updates.swift"

MUTANTS = [
    ("a downloaded image is opened without a look at its signature", INSTALLER, "        try verifier.verifyImage(image)\n", ""),
    ("the app of an image is put in place without a look at its signature", INSTALLER, "        try verifier.verifyApp(staged)\n", ""),
    ("the app that is in place now is not looked at", INSTALLER, "            try verifier.verifyApp(app)\n", ""),
    ("an app that does not pass in its place stays there", INSTALLER, "            _ = Self.swap(staged, app)\n", ""),
    ("an app in an image that is a link is put in place", INSTALLER,
     "isSymbolicLink == false else { throw UpdateError.untrusted }", "isSymbolicLink != nil else { throw UpdateError.untrusted }"),
    ("another app of the developer takes the place of Right Here", INSTALLER,
     '              information["CFBundleIdentifier"] as? String == AppIdentity.hostBundleID,\n', ""),
    ("an image may hold another version than was offered", INSTALLER,
     ',\n              information["CFBundleShortVersionString"] as? String == release.version else', " else"),
    ("an older version is installed over a newer one", INSTALLER,
     "guard AppRelease.isNewer(release.version, than: running) else { throw UpdateError.untrusted }", "_ = running"),
    ("an image of another size than GitHub said is opened", INSTALLER, "        guard size == release.size else { throw UpdateError.incomplete }\n", "        _ = size\n"),
    ("two installations run at once", INSTALLER,
     "do { lock = try await FileLock.acquire(lockFile, timeout: .zero) } catch { throw UpdateError.busy }",
     "do { lock = try await FileLock.acquire(lockFile.appendingPathExtension(UUID().uuidString), timeout: .zero) } catch { throw UpdateError.busy }"),
    ("a process under test replaces an app", INSTALLER, "        try RealHomeGuard.checkSystemWide(environment: environment)\n", ""),
    ("an app for a newer macOS is put in place", INSTALLER,
     "AppVersion($0) }), let system, system < minimum {", "AppVersion($0) }), let system, false, system < minimum {"),
    ("a release for a newer macOS is downloaded", INSTALLER, "        try supports(release)\n", ""),
    ("an update does not have to be notarized", SIGNATURE, ' and notarized" }', '" }'),
    ("an update of any developer is accepted", SIGNATURE, ' and certificate leaf[subject.OU] = \\"\\(team)\\"', ""),
    ("any text becomes a part of the requirement as the team", SIGNATURE,
     "guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isUppercase) }) else { return nil }", "guard !team.isEmpty else { return nil }"),
    ("a redirect leads to any host", SOURCE, 'return host == "github.com" || host == "api.github.com" || host.hasSuffix(".githubusercontent.com")', "return !host.isEmpty"),
    ("a redirect leads away from HTTPS", SOURCE, 'url.scheme == "https", ', ""),
    ("rh under test asks GitHub", SOURCE, '        guard environment["RH_NO_UI"] == nil else { throw UpdateError.unreachable }\n', ""),
    ("GitHub is asked before the person answered", CHECKER, "guard allowed == true, ", "guard allowed != false, "),
    ("GitHub is asked at every click", CHECKER, ", store.claimCheck(at: now()) else", " else"),
    ("several clicks at one moment ask several times", STORE, "            record.nextCheck = now.addingTimeInterval(UpdateRecord.retry)\n", ""),
    ("a tag that is no version becomes a part of an address", RELEASE, "        guard Self.isVersion(version) else { return nil }\n", ""),
    ("a draft is offered", RELEASE, "answer.draft != true, ", ""),
    ("a prerelease is offered", RELEASE, "answer.prerelease != true,", "true,"),
    ("an image of any size is downloaded", RELEASE, "(1...Self.largestImage).contains(image.size)", "image.size > 0"),
    ("a version the person skipped is offered again", RECORD, "newest != skipped, ", ""),
    ("the window looks for updates before the person answered", MODEL,
     "await updates.look(allowed: snapshot?.checksForUpdates)", "await updates.look(allowed: true)"),
    ("an assistant allows the check for updates by itself", "Sources/RightHereCore/Config/ConfigTrust.swift",
     '        "updates.check": "it lets Right Here connect to GitHub once a day",\n', ""),
    ("a copy from the sync folder allows the check for updates", "Sources/RightHereCore/Config/LaunchCommands.swift",
     "        if config.checksForUpdates == true {\n", "        if false {\n"),
]
