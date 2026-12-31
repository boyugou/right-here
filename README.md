<div align="center">

<a href="https://boyugou.github.io/right-here/"><img src="docs/images/icon.png" alt="Right Here website" width="76" height="76"></a>

# Right Here

Right-click a folder in Finder to open it in your terminal, editor or AI agent.

**[Download Right Here](https://github.com/boyugou/right-here/releases/latest/download/Right-Here.dmg)** · macOS 15+<br>
**[Right Here for Finder on the Mac App Store](https://apps.apple.com/app/id6840927510)** · macOS 15+<br>
Both editions require Apple silicon.

[Try the Finder menu](https://boyugou.github.io/right-here/#try) · [Install and set up](#install)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/demo-static.svg">
  <img src="docs/images/demo.svg" alt="Animation: a right-click on the folder app opens the Right Here menu. Claude Code Here opens Ghostty in that folder and types claude." width="760">
</picture>

</div>

## Editions

**Mac App Store availability.** The Store features and instructions below describe 1.1.0, currently in development. The public version, 1.0.1, offers six path formats and built-in file templates. If **Open With** fails from its Finder menu, open the app and choose the item in the window.

| Choose | Best for | Requires |
| --- | --- | --- |
| [Right Here](https://github.com/boyugou/right-here/releases/latest/download/Right-Here.dmg) | Custom Finder menus, terminal commands, coding agents, Git worktrees, Shortcuts, CLI and MCP | macOS 15+ |
| [Right Here for Finder](https://apps.apple.com/app/id6840927510) | Opening selections in your terminal, editor and other apps, asking an agent about files, copying paths and repository links, creating documents, and Shortcuts | macOS 15+ |

You can install both on the same Mac. The App Store edition runs in the macOS sandbox, which does not let an app type commands into a terminal. For agent presets, start options, WezTerm, kitty and Alacritty, Git worktrees, the action panel or the `rh` command, choose the direct download. [What each edition can do, and why](docs/decisions/0055-the-store-edition-does-more.md).

## Install

### Mac App Store

1. Get [Right Here for Finder](https://apps.apple.com/app/id6840927510) and open it.
2. Click **Finder Extension Settings** and turn on **Right Here for Finder**. Right-click a file or folder in Finder to open it in your terminal or editor, copy its path, make a new file or ask an agent about it. The first time you open an item, confirm its folder in the macOS panel. Choose a parent folder only if you want to include its other projects. Remove access in Settings.
3. To work in the window, select items in Finder and press **Shift-Command-J**. This also works in iCloud Drive, where Finder shows no menu. Dropping files on the window works too.
4. Choose **Ask an Agent** and type your request. Review the draft in Claude Code, Claude or Codex before sending. This option appears when a supported app has registered its link. If Claude Code is missing, [use it once in an interactive session](https://code.claude.com/docs/en/deep-links). [Claude Desktop](https://support.claude.com/en/articles/14729294-open-claude-desktop-with-a-link) asks you to confirm the project folder.
5. In **Right Here for Finder → Settings**, use **Open With** for default apps and **New File** for templates. To revoke access to a project, open **Folder Access** and click **Remove Access** next to the folder. The files stay where they are.
6. For a file in a Git repository, press **Option-Command-L** in the window to copy its link. Right Here reads Git data locally. If it cannot read the repository yet, select the project folder when prompted.

The store edition keeps its settings and template copies on this Mac. It does not sync them with the direct edition or through iCloud. If both extensions are on and show duplicate actions, turn off the extension you do not use in System Settings. Both apps remain installed.

### Direct download

1. [Download the signed and notarized DMG](https://github.com/boyugou/right-here/releases/latest/download/Right-Here.dmg).
2. Open the DMG and drag **Right Here** into **Applications**.
3. Open **Right Here** from **Applications**.

<details>
<summary>Install with Homebrew</summary>

```sh
brew install --cask boyugou/tap/right-here
```

Open **Right Here** from **Applications**.

</details>

## Set up

The following instructions apply to the direct download and Homebrew installations.

1. Choose your terminal, editor and AI agents. Click **Set Up**.
2. If Right Here asks you to turn on its Finder extension, click **Finder Extension Settings**. Turn on **Right Here**.
3. In Finder, right-click a local folder. Choose the terminal action shown on **Overview**, such as **Open in Terminal** or **Open in Ghostty**.

Your terminal opens in that folder. When you first start an agent in your terminal, macOS may ask for permission. Choose **Allow**.

**If the menu is missing**, open **Checks** in Right Here. Finder shows no such menu in iCloud Drive. Press **⇧⌘L** there instead.
This includes Desktop and Documents if they sync with iCloud. [Troubleshoot the Finder menu](docs/TROUBLESHOOTING.md#the-finder-menu-does-not-show).

You can also [set up from a terminal](#use-the-command-line) or [set up with an AI assistant](docs/AGENT_SETUP.md).

## What Right Here does

Right Here adds a menu to Finder. Right-click a folder, a file or the empty part of a window. Then choose an action:

| Action | What it does |
| --- | --- |
| **Open in a terminal** | Opens the folder in Ghostty, Terminal, iTerm2, WezTerm, kitty, Alacritty, Warp, cmux, or a terminal that you add. Agents start in all of these but Warp and cmux. They start in a terminal that you add when its `run_args` say how it runs a command. |
| **Open in an editor** | Opens the folder or the files in VS Code, Cursor, Zed, Xcode or another editor. |
| **Start an AI agent** | Starts Claude Code, Codex, Gemini CLI or another agent in the folder. Your login shell runs it, with your `PATH` and aliases. |
| **Ask an agent** | Starts an agent with your own words and the selected items. Choose **Ask an Agent…** and type what you want. |
| **Agent presets** | Starts an agent with a prompt that names the selected files: Review, Explain, a test plan, or your own. |
| **New File** | Makes a text file, a Markdown file, a blank Word, Excel or PowerPoint document, or a file from your own template. |
| **Copy Path** | Copies the path in the form that you need: full, from your home, from the git root, or as an `@` mention for an agent. |
| **Reveal in Finder** | Selects the items in a Finder window. Not in the menu at first. |
| **Repository link** | Copies or opens the page of the file on GitHub, GitLab, Codeberg or Bitbucket, at the commit that you have checked out. Not in the menu at first: see below. |

### Find an action with the keyboard

Press **⇧⌘L** in Finder. A panel lists the actions of the menu for the selected items, or for the open folder when nothing is selected. Type a
few letters and press Return. It works in every folder, also in iCloud Drive, where Finder shows no Right Here menu. The first time, macOS asks
whether Right Here may control Finder: the panel needs that to know what is selected.

The beginnings of the words are enough: "cch" finds Claude Code Here, and "vscode" finds Open in Visual Studio Code. A Chinese menu is found with pinyin
too. When you choose a row that is not the first, the panel puts it first the next time you type the same letters.

To use another key, open System Settings › Keyboard › Keyboard Shortcuts › Services and find **Right Here…**.

### Ask an agent about the selected files

Select files, right-click and choose **Ask an Agent…**. Type what you want in your own words, such as "put these notes on one page", and press Return. Your first
agent starts in your terminal, with your request and the names of the selected items. To ask another one, press the down arrow first. The agent keeps its
permission prompts on, even if you switched them off in Right Here.

**⇧⌘L** does the same: when no action has the words that you type, the panel offers your agents.

From a terminal: `rh run agent.claude --prompt "Compare these" a.md b.md`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
  <img src="docs/images/panel-light.png" alt="The action panel. Below a search field are the actions: Open in Ghostty, Open in Visual Studio Code, Claude Code Here, Codex Here and more. The last line names the folder." width="560">
</picture>

### Change the Finder menu

1. Open Right Here and choose **Finder Menu**.
2. Drag a line to move it. Uncheck a line to take it out.
3. Under **Not in the Menu**, click an item’s name or checkbox to add it. Choices include Reveal in Finder, Copy Repository Link, Open Repository Page and menu groups.
4. Click the arrow at the end of **Open With**, **New File** or **Copy Path** to choose what the submenu holds.

In **Finder Menu**, switch between a folder background, one file and two files to see where each entry appears. A preset can require files or limit how many it accepts. Each change is in Finder the next time you open the menu. Press ⌘Z to take changes back.

From a terminal: `rh config add menu.items repository.copy-link`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/setup-dark.png">
  <img src="docs/images/setup-light.png" alt="The Right Here setup window on its Finder menu page. The menu for a folder shows Open in Ghostty, Open in Visual Studio Code, Open With, Claude Code Here, Codex Here, Ask an Agent, More Agent Options, New File and Copy Path." width="720">
</picture>

The same actions also run from:

- the `rh` command;
- Quick Actions (right-click, then **Quick Actions**). They are also Services, so you can give one a keyboard shortcut for the items
  selected in Finder: System Settings › Keyboard › Keyboard Shortcuts › Services;
- the Shortcuts app, Siri and Spotlight, where a shortcut can also pick one of your pinned or recent folders;
- AI assistants.

## Update or uninstall

Choose **Right Here → Check for Updates…**, or run `rh update`. Right Here downloads the new version, checks its signature, replaces
itself and opens again. It can look once a day if you allow it. A waiting update is then the last line of the Finder menu.
From 1.4.6 or older, quit Right Here, replace the app with the one in the [latest DMG](https://github.com/boyugou/right-here/releases/latest) and open it again.
Your configuration stays in place. [Update guide](https://boyugou.github.io/right-here/docs.html#update) · [Release notes](https://github.com/boyugou/right-here/releases/latest)

To uninstall, run `rh uninstall` to remove the Finder integration and keep your config file.
Then move the app to the Trash. For a Homebrew cask, run `brew uninstall --cask right-here` after `rh uninstall`.

## Use the command line

When you choose **Claude Code Here** in Finder, the direct edition passes the project folder to its bundled command, `rh`. You can also call it from a shell or script. For example, `rh run agent.codex --worktree` starts Codex in a separate working copy of the current Git project.

To do the initial setup from a terminal, use the command for your installation.

**DMG in `/Applications`**

```sh
"/Applications/Right Here.app/Contents/Helpers/rh" setup
```

**DMG in `~/Applications`**

```sh
"$HOME/Applications/Right Here.app/Contents/Helpers/rh" setup
```

**Homebrew cask**

```sh
rh setup
```

Append `--dry-run` to preview the changes. Setup links the command as `~/.local/bin/rh` and shows how to add that directory to your
shell's `PATH` if needed. To use an AI assistant, press **Copy Setup Prompt for AI** in the app and paste the prompt into your assistant.

| Command | What it does |
| --- | --- |
| `rh setup` | Sets up everything. `--dry-run` shows what it would do. |
| `rh menu` | Shows the Finder menu for the current folder. `--explain` says why an item is missing. |
| `rh actions` | Lists the actions that you can run here. |
| `rh run agent.claude` | Starts Claude Code in the current folder. |
| `rh run agent.codex --worktree` | Starts Codex in a new git worktree. Your working copy does not change. |
| `rh run copy-path.git-relative src/main.swift` | Copies the path of a file, from the git root. |
| `rh doctor` | Checks the setup and says what to fix. |
| `rh doctor --probe-launch` | Proves that a click can start an agent. A terminal window opens and closes. |

Add `--dry-run --json` to `rh run` to see what an action would do, without doing it.

## Configure

Right Here keeps its settings in one text file, `~/.config/right-here/config.toml`:

```toml
[general]
terminal = "ghostty"
editor = "vscode"
agents = ["claude", "codex"]

[agent.claude]
command = "claude --model opus"
```

- **In the setup window**, every page changes the config file. The window saves each change at once, and **Undo** takes it back.
- **With `rh config`**, change one setting at a time. For example: `rh config set general.terminal ghostty`, `rh config add menu.items open.app.zed --at 3`, `rh config undo`. Your comments stay in the file.
- `rh config validate` checks the file. `rh docs config` lists every setting.
- `config.local.toml` holds the settings of this Mac only. `rh config sync` copies `config.toml` to your other Macs, through a folder
  that you choose: iCloud Drive, Dropbox or a git checkout.

## Use with AI assistants

Connect an assistant when you want to use Right Here from an existing conversation. For example, select two files in Finder and ask “Which files have I selected?” macOS may ask you to allow the connection to Finder. You can also ask “Show the files you just changed in Finder.”

**Claude Code.** Install the plugin ([`plugins/right-here`](plugins/right-here/README.md)):

```sh
/plugin marketplace add boyugou/right-here
/plugin install right-here@right-here
```

**Other apps (MCP).** MCP, the Model Context Protocol, is the way AI apps use tools. Add `rh mcp` as a server that the app starts and
talks to over standard input and output (a "stdio" server). Use the full path of `rh`, because apps that start from the Dock do not find it on their `PATH`. The **AI Assistants** page of the app has **Copy MCP Configuration**, which writes the right path for this Mac:

```json
{
  "mcpServers": {
    "right-here": { "command": "/Users/you/.local/bin/rh", "args": ["mcp"] }
  }
}
```

| Tool | What it does |
| --- | --- |
| `right_here_actions`, `right_here_menu`, `right_here_catalog` | List the actions, the Finder menu, and the terminals, editors and agents. |
| `right_here_run` | Runs an action. Use `dry_run` first. |
| `right_here_finder_selection` | Reads what is selected in Finder. |
| `right_here_config_get`, `right_here_config_edit`, `right_here_config_validate` | Read, change and check the config. |
| `right_here_doctor`, `right_here_docs` | Check the setup, and read the guides. |
| `right_here_bookmarks`, `right_here_worktree` | List pinned and recent folders, and manage the git worktrees that Right Here made. |

Through these tools, an AI assistant cannot change by itself which program a click starts, or switch off an agent's permission prompts. It proposes the change. You look at it and apply it on the **Config** page of the app, or with `rh config pending`. An assistant that runs commands in your shell runs `rh` as you do; the setup guide tells it to wait for your yes before such a change.

To let an assistant set Right Here up, give it [`docs/AGENT_SETUP.md`](docs/AGENT_SETUP.md) (also `rh docs agent-setup`).

## Safety

- **File names are data.** Right Here passes paths to apps as arguments, never as shell text. Where a name must be typed into a shell, one tested function writes it so that zsh, bash, fish, tcsh, nushell and PowerShell all read it as it is.
- **A terminal only gets folders.** A terminal runs a file that it gets, so Right Here never gives it one.
- **Agents keep their permission prompts** unless you switch them off. A preset and a request of your own keep them even then. An alias of your shell that adds
  an agent's flag to skip them switches them off for every start; `rh doctor` names such an alias.
- **You approve what starts.** Through the MCP tools, an AI assistant proposes a change of what a click starts; it does not make it. A config from a sync folder that would start something new is pulled only with your yes to the list it shows.
- **Your own Quick Actions stay yours.** Right Here never replaces or removes a Quick Action it did not write.
- **No telemetry.** The only thing Right Here connects to is GitHub, for updates, and only after you say yes. It sends nothing about you or your files. An update is installed only when the same developer signed it and Apple notarized it.

[`docs/DESIGN.md`](docs/DESIGN.md) (section 9) has the full list. [`SECURITY.md`](SECURITY.md) says how to report a problem.

## How it works

```mermaid
flowchart LR
    you(["You"]) -- "right-click" --> menu["Finder menu<br/>(Finder extension)"]
    menu -- "a small script" --> rh["rh run (an action)"]
    terminal(["Your shell"]) -- "rh run" --> rh
    assistant(["AI assistant"]) -- "MCP" --> mcp["rh mcp"] --> rh
    config[("config.toml")] -.-> menu
    config -.-> rh
    rh --> apps["Terminal · Editor · Agent"]
```

- The Finder extension reads your config file and builds the menu. It is sandboxed and has no network access.
- A click runs `rh` through a small script that the Finder extension is allowed to start (`rh setup` writes it to
  `~/Library/Application Scripts/com.boyugou.righthere.FinderExtension/`). The script runs as you, outside the sandbox. `rh` opens the
  app, or types the agent's command into your terminal.
- Apart from the Finder extension, which macOS keeps loaded while Finder runs, Right Here runs nothing in the background. `rh` runs only
  when something calls it.

## Status

Right Here has been public since 1.0 (2026-10-29). Config keys and the command line's output can still change from one version to the next, and the
[CHANGELOG](CHANGELOG.md) says what changed.

Tests cover the planning code, the command line, the Quick Actions, the MCP server and the plugin. They use temporary folders and real shells. Each change is also
tried in the real Finder on macOS 15 and 26: the first setup, the menu, an agent and a preset in Terminal, a Quick Action and the action panel. Agents were started in iTerm2,
Ghostty and Alacritty, folders were opened in Warp and cmux, and the actions were run in Shortcuts.

Not tried on a real Mac yet: the window of WezTerm and of kitty, the actions in Spotlight, and the panel and config sync in a real iCloud Drive.
[`docs/development/MANUAL_CHECKS.md`](docs/development/MANUAL_CHECKS.md) lists what needs a person.

[Build Right Here from source](docs/development/SETUP.md#build-and-install) · [Contributor documentation](docs/INDEX.md) · [Changelog](CHANGELOG.md)

## Languages

The app and the Finder menu are in 30 languages, including Arabic, Hebrew, Persian and Urdu. They follow the language of your Mac, or the one
you choose on the Overview page of the app. The translations are machine-made, and a second model has read each language against the English; no native speaker has yet, and corrections are welcome. The `rh` command stays in English, for scripts.

## License

Apache-2.0. See [`LICENSE`](LICENSE).
