# 0050: The panel's search knows abbreviations, pinyin and what was chosen before

Date: 2026-12-23. Status: decided, on `next`.

## The problem

[The action panel](0045-a-panel-where-finder-shows-no-menu.md) is opened to run one action with a few keys. Its search ranked every row by its text alone:

- With several agents and editors, "c" fits Claude Code, Codex, Cursor and more. Somebody who wants Codex went down to it each time.
- The first letters of the words counted only from the first word on. "vsc" found Open in Visual Studio Code by luck, through the action's id, and "clcode" found nothing.
- A Chinese menu could be searched with Chinese characters only. In Finder a person may well have the Latin keyboard on, and would have to switch the input method for one word.

## Decision

- **The beginnings of words that follow each other find a row**, from any word on and with any number of letters of each: "cch", "clcode", "vsc", "vscode".
- **The sound of a title in another script finds it too.** macOS writes the title in Latin letters (`StringTransform.toLatin`), and the same rule applies to the syllables: 终端 is
  found by "zhongduan", "zhongd" and "zd". What the title says in its own letters is closer than its sound.
- **The panel remembers a choice that was not the first row.** For the letters that were typed, the chosen action is first the next time. Choosing the first row again forgets it.
- **Nothing else changes the order.** Without a word the panel shows the order of the menu, which the person can change.

`PanelMemory` holds at most 50 choices, the letters (40 at most) and the action's id, in `panel.json` beside the config, readable by the person only. It can only move a row that the
menu has and that fits what is typed. A file that does not read is an empty memory.

## Reason

A key and two letters are only fast when their result is known before it is read. So the memory is for exactly the letters that were typed, and it takes one choice to teach and one
to take back. An order that follows how often something is used changes at moments nobody can name.

Most people will have no such file: whoever takes the first row leaves nothing.

## Evidence

Measured on macOS 27 with Chinese, Japanese, Korean and other titles, in a small program that does only this:

| Question | Answer |
| --- | --- |
| Latin letters of one title, the first time in the program | 30 ms |
| Of 60 titles afterwards | 2 ms |

So the sound of a title is made when a letter is typed that its own text does not have, and not when the panel opens.

The order was tried with some thirty queries on the menu of eight apps, five kinds of files and six path formats, in English, Chinese and Japanese. One was wrong: "wj" had
相对主文件夹的路径 before 文件名. So a sound that begins with the first character is closer than one that begins later.

`toLatin` gives the Chinese reading of the characters in a Japanese title. Its kana are right: "taminaru" finds ターミナル.

## Alternatives

- **Recently or often used actions first, also without a word.** Return would run something else than the day before, in a panel that is used without looking.
- **The same in `state.toml`.** That file refuses a field that it does not know, so an older version on the same Mac would lose the pinned folders.
- **Any letters in their order ("ogt" for Open in Ghostty).** With 30 rows, three letters fit most of them.
- **A dictionary of pinyin in the app.** macOS has one.
