# Roadmap

## Working

**The product**

- **[Right Here for Finder](https://apps.apple.com/app/id6840927510).** The Mac App Store edition opens selections, copies paths and creates documents with a system Save dialog. [Compare editions](docs/decisions/0037-two-macos-editions.md).
- **The Finder menu.** Open in a terminal or an editor, Open With, start an agent, agent presets, New File and Copy Path. The extension builds
  the menu from prebuilt templates and does no network or other slow work.
- **The action panel.** ⇧⌘L in Finder lists the same actions, to be found by typing. It works in iCloud Drive, where Finder shows no menu of an
  extension ([ADR 0045](docs/decisions/0045-a-panel-where-finder-shows-no-menu.md)).
- **`rh`.** The commands: run, actions, menu, agents, apps, pin, unpin, pins, recents, worktree, config, setup, init, install, uninstall, docs,
  doctor, finder, mcp and probe.
- **`rh setup`.** One command does the whole first setup, and you can run it again at any time. Its report ends with what only you can do,
  also as `--json`. The first run of the setup window runs the same code.
- **The setup window.** Eight pages: Overview, Finder menu, Agents, Config, Checks, AI Assistants, Worktrees and Folders. You can change almost
  every setting there, and each change can be undone ([ADR 0026](docs/decisions/0026-one-config-two-editors.md)). Install or Repair says each
  step while it runs; a check that the window can fix has a button under it; the Agents page says which agents your login shell finds, and
  where; a change that renames or adds a Quick Action updates it at once.
- **One copy of the app.** An older copy, or a second copy of one version, says which copy to keep and sets nothing up, from the window or from
  `rh setup`. The doctor lists the installed copies when there is more than one.
- **Repository links**: Copy Repository Link and Open Repository Page give the selected item's page on GitHub, GitLab, Codeberg or
  Bitbucket at the checked-out commit, and refuse a commit that is not pushed or a file that is not in it
  ([ADR 0033](docs/decisions/0033-links-to-the-git-host.md)). Add them on the Finder Menu page.
- **Quick Actions**, made from the config. The doctor notices when they differ from it.
- **Shortcuts and Spotlight.** Four App Intents: Open in Terminal, Start AI Agent, Create New File and Copy Path. Each can take a
  pinned or recent folder picked from a list (a Saved Folder) instead of a folder given as a file. Start AI Agent asks first when the agent
  starts without its permission prompts and the folder is not one you pinned, since a shortcut can come from anyone.
- **AI assistants.** The MCP server (12 tools) and the Claude Code plugin with three skills. An assistant cannot change by itself which program
  a click starts: it proposes the change, and you apply it.
- **Agents in git worktrees**, pinned and recent folders, and agents that start without their permission prompts only when you turn that on.
- **Config sync** through iCloud Drive or any folder. A pull asks before it takes a program from the folder.
- **Updates.** The app replaces itself with a newer signed and notarized version, from its window or with `rh update`. It looks for one once a day
  only after you say yes ([ADR 0043](docs/decisions/0043-updates-in-the-app.md)).
- **30 languages** for the menu, the window, the alerts and the permission texts. They follow the Mac's language, or the one chosen on the
  Overview (`general.language`). Machines made the translations, and a second model has read each language against the English; a
  native speaker has not yet.

**Terminals**

- Tried from the real Finder on macOS 15 and 26: Terminal, iTerm2 (3.0 and later) and Ghostty (1.3 and later for commands), both with tabs and splits, and
  Alacritty ([ADR 0047](docs/decisions/0047-terminals-tried-in-ci.md)).
- Built in, not tried yet: WezTerm and kitty. `rh doctor --probe-launch` checks yours.
- Warp opens a window or tab in a folder through the `warp://` links its documentation gives (not tried yet); it cannot run a
  command. cmux is handed the folder. A config entry (`open_args`, `run_args`) can make any terminal start agents.

**Quality**

- Repeated independent reviews ([ADR 0008](docs/decisions/0008-independent-review.md)). Each finding is fixed with a test that fails on the
  old code.
- A mutation check: `script/mutation_check.py` removes each protection in a copy of the code and expects a test to fail.
- `rh doctor --probe-launch` starts a terminal through the Finder extension, to prove that a click reaches a login shell in the right folder.
- The setup guide for AI assistants (`rh docs agent-setup`) was tested with new agents in five setups
  ([`docs/development/SETUP_EVALUATION.md`](docs/development/SETUP_EVALUATION.md)).

**Distribution**

- A notarized DMG is attached to each release on GitHub (the latest is `v1.5.1`).
- Homebrew, from the tap [boyugou/homebrew-tap](https://github.com/boyugou/homebrew-tap): `brew install --cask boyugou/tap/right-here`
  (the app, `rh` included) or `brew install boyugou/tap/rh` (the command-line tool alone, built from source with Xcode 26 or later), one or
  the other. Each release updates the tap, and the tap's CI installs both.

## Next

**1.6, the action panel.** It is on the branch `next` and comes out on 2027-01-12 at the earliest
([when a version is released](docs/development/WORKFLOW.md#when-a-version-is-released)). Left to do:

- Remove each protection in the changed files and see a test fail (the mutation check in CI).
- Try the panel in a real iCloud Drive, for which a CI machine has no account.
- The website's text for 1.6 is in English on the branch `topic/site-1.6`. When the app's text no longer changes, translate the new keys into the other 29 languages.
  Then make new pictures of the setup window (they show the version), set the date of the privacy policy, and publish.
- After the release, let 1.5.0 update itself to it from its window, in CI.

**After that:**

[`docs/development/MANUAL_CHECKS.md`](docs/development/MANUAL_CHECKS.md) lists the steps of the checks that need a real Finder and real
terminals.

- Try a click on items in Desktop and Downloads. The check in CI does it in Documents.
- Try WezTerm, kitty and Warp on a real Mac. Agents in Warp (only through a saved Tab Config) and in cmux (its
  socket takes outside programs only when the person allows it) wait for someone who uses them (ADR 0025).
- The cask in Homebrew's own repository, so that `brew install --cask right-here` works. Homebrew takes a package that its author
  submits once the repository is 30 days old (from 2026-11-28) and has 225 stars, 90 forks or 90 watchers (75, 30 or 30 when someone
  else submits it). The tap's CI runs the audit of a new package to show what is left.
- Review of the translations by native speakers.
- Validate store-edition Finder grants across local and cloud folders, and exercise each installed vendor URL handler with internal testers ([edition scope](docs/decisions/0037-two-macos-editions.md)).

## Ideas, ranked

Each idea needs a short decision record before it is built.

1. **Self-hosted git hosts** for the repository links (a company's GitHub Enterprise or GitLab), as a setting that maps a host to one of
   the four forms ([ADR 0033](docs/decisions/0033-links-to-the-git-host.md)). When someone asks.

Project-local settings (a `.right-here.toml` at the git root, behind a step of trust) were considered and not built: the menu could not
show them, what is left is a terminal placement, and an agent in the folder could grant the trust itself
([ADR 0031](docs/decisions/0031-no-settings-from-the-folder-acted-on.md)).

## Open

- Agent detection and the doctor's look at the `PATH` when the login shell is elvish, xonsh or PowerShell: the lookup is written for
  POSIX shells, fish and nushell, so such a shell may answer nothing (the rows then say "unknown", never "missing"). Not tried with a
  real one yet. In elvish, Terminal and iTerm2 start no agent either, since it does not know the `&&` of the typed line.
- Whether `rh`, started through the runner script, can look at items in Desktop, Documents and Downloads. If it cannot, the action stops with
  an error that names the permission. It never opens another folder instead. Only a real click shows which case it is.
