import Foundation
import RightHereCore
import RightHereKit

// The launch test of the Checks page (Test Terminal Launch).
extension SetupModel {
    /// The answer of a launch test, and what was tested: the terminal a click uses, and where its session opens.
    struct LaunchTest {
        struct Subject: Equatable {
            var terminal: String?
            var placement: TerminalPlacement?

            init(_ general: GeneralSettingsState?) {
                terminal = general?.usedTerminal
                placement = general?.effectivePlacement
            }
        }

        var check: DoctorCheck
        var subject: Subject
    }

    /// Has the Finder extension start a throwaway terminal session that runs a typed command, the way a menu click starts an
    /// agent, and puts the answer in the list of checks. A window opens and closes; the first time, macOS asks whether Right Here
    /// may control the terminal. Only that one check is asked again, not the whole doctor.
    func testLaunch() async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        isTestingLaunch = true
        say(nil)
        let subject = LaunchTest.Subject(general)
        let check = await actions.launchCheck()
        launchTest = LaunchTest(check: check, subject: subject)
        checks = checks.replacingOrAppending(check)
        isTestingLaunch = false
        isWorking = false
        if let detail = check.detail { announce(localizer.render(detail)) }
    }

    /// The answer is kept through refreshes, which read the checks and do not run the test. It says nothing of another terminal, and the failed one's advice is to choose another: the row
    /// stayed, with "needs attention", until the app was opened again.
    func forgetLaunchTestOfAnotherTerminal() {
        guard let launchTest, launchTest.subject != LaunchTest.Subject(general) else { return }
        self.launchTest = nil
        checks.removeAll { $0.id == .finderLaunch }
    }
}
