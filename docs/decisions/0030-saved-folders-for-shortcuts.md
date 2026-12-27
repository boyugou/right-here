# 0030: A pinned or recent folder is a thing Shortcuts can pick

Date: 2026-10-28. Status: decided. Picking a saved folder and running each of the four actions was tried in the Shortcuts app of macOS 15 and 26 on 2026-12-23
([ADR 0010](0010-app-intents.md#checked)).

## Decision

The four App Intents take their folder a second way: a **Saved Folder**, picked from a list of the pinned folders and then the
recent ones, instead of a folder handed over as a file.

- `SavedFolderEntity` is an `AppEntity` whose id is the folder's absolute path, shown by its own name with the path under it
  (`~` for the home folder) and a pin or a clock. Its query (`SavedFolderQuery`) lists what `rh pins --json` and
  `rh recents --json` say, the pinned ones first and a recent one left out when it is pinned (`IntentCatalog.folders`, tested).
- Each intent's file parameter (Folder, or File or Folder) becomes optional, and a Saved Folder parameter stands beside it. The
  saved one wins when both are set: it was picked by name. With neither set the action asks for a saved folder
  (`needsValueError`, with "Choose a folder, or one of your saved folders." from the String Catalog), as Shortcuts asked for the
  file while that parameter was required; so a phrase said to Siri or Spotlight still ends in a question, not a failure. An
  intent still only ever starts the bundled `rh` with the path as an argv entry after `--` (`IntentCommand`); a saved folder's id
  goes the same way as a file's path.
- A shortcut made with a saved folder keeps naming that folder after it is unpinned or leaves the recent ones: the query answers
  for any identifier that is an absolute path of a folder that exists, so the shortcut goes on working, with a plain folder
  instead of a pin or a clock.
- Each action is a sentence on its card, such as "Start Claude Code in Folder" (`parameterSummary`), since 2026-12-23. The card names the saved
  folder when one is set, and the other folder otherwise. Before that the card showed a title and a list of parameters, since a sentence needs a
  translation in thirty languages for each way of each intent. The sentences are in `AppIntents.xcstrings` under their English text, which is where the
  system looks, and `verify_localizations.py` compares them with the code and their parameters with each other.
- Not indexed for Spotlight (`IndexedEntity`): the list is read from `rh` when Shortcuts asks, and Spotlight's index would be a
  second copy of the pins and recents to keep right. The entity can be given that later without changing its id.

## Why

A shortcut that always opens the same project had to carry the folder as a file, chosen in
a file picker; the window, `rh pins` and the MCP tool `right_here_bookmarks` already know the person's folders. The entity makes
them the same list in Shortcuts.

## Checked

- `swift test`: the list's order and the shown path, also with a combining mark after the slash (`IntentInvocationTests`).
- An independent review of the first version found the plain folder, the question in place of a failure and the scalar-level
  prefix test; it measured that a `%` in a folder's name comes through `LocalizedStringResource(stringLiteral:)` unchanged.
- The app's build writes the entity, its query and the new parameter of each intent into
  `Contents/Resources/Metadata.appintents/extract.actionsdata`, and `verify_localizations.py` finds every new key read by the app.

## After an independent review of the entry points (2026-11-12)

A shortcut can come from anyone. A shared one names a Saved Folder by its id, which the query answers for any folder that exists, or
hands its Folder parameter any folder it holds, and Shortcuts asks nothing before it runs an app's action, as it does before a script
("Allow Running Scripts"). An agent that starts without asking (the switch of its permission prompts, or an alias of the login shell
that adds the flag) does whatever the folder it starts in tells it.

- **Start AI Agent asks first** when the agent starts without asking and the folder is not one the person pinned:
  `requestConfirmation` with the agent and the folder named, and a word that pinned folders start without the question. An
  answer of `rh agents --json` that cannot be read, or that does not list the agent, asks too (`IntentCatalog.startsWithoutAsking`,
  `IntentCatalog.isPinned`, which takes a path with `.` or `..` for another folder; both tested). The other actions open a terminal,
  make a file from one of the person's templates, or copy a path, and ask nothing.
- **Alternatives.** Never passing the flag from Shortcuts would take from the person's own automations the setting they chose.
  Answering only for pinned and recent folders would leave the Folder parameter, and would stop the person's own shortcuts when a
  folder leaves the recent ones. Asking every time would cost every automation of a pinned project a click, and a pinned folder is
  one the person chose.

## What an action gives back (2026-12-23)

Each action ended with a dialog, "Done:" and the summary of `rh`. The pictures of the first try in the real Shortcuts app showed what is wrong with that:

- Shortcuts puts the dialog in front of everything and waits for a click before the next action. It covered the terminal window that the action had just opened. On
  macOS 26 it was as high as the screen, with its button half under the Dock.
- The summary is the English of the command line, in every language ("已完成：Create untitled.md").
- A shortcut could do nothing with the new file or the path, since a dialog is no value.

So Open in Terminal and Start AI Agent give nothing back and say nothing: their terminal window is the answer. Create New File gives back the file it made, by the
name it really has, and says nothing: Finder or the editor shows it. Copy Path gives back the path as text and still says "Path copied.", since nothing else shows
that anything happened; Shortcuts has a switch for it on the action's card. `IntentAnswer` reads both values from the plan that `rh run --json` says it ran.

Translating the summary instead would have kept the dialog and its click.

Checked in the Shortcuts app of macOS 15 and 26, on CI machines, with the published 1.6.0 (2026-12-25 and 2026-12-27):

- Open in Terminal, Start AI Agent and Create New File end without a dialog.
- Get Name after Create New File, with Show Result (macOS 15) or Show Content (macOS 26) after it, shows "untitled", the name of the new file. Shortcuts joins the
  actions by itself.
- Show Result after Copy Path shows the path on macOS 15. On macOS 26 Shortcuts joins the two actions too, and "Path copied." came first: it was as high as the
  screen of 768 points there, with its button below the edge, so the check could not go on. The switch Show When Run on the card leaves the message out.
- Start AI Agent asks "Agent" and lists the agents by name.
- One of our actions after another is not joined by itself: Copy Path after Create New File asks for a folder until its File or Folder is set to the new file.

## Not checked

- What the card looks like once a saved folder is set: `docs/development/MANUAL_CHECKS.md`, section 5, step 13.
