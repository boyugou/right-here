# Right Here

Read [docs/INDEX.md](docs/INDEX.md) for the architecture, user-facing guides and development procedures. Start development by fetching origin and comparing the checkout with `origin/next`. [How we work](docs/development/WORKFLOW.md) has the branches, what runs where and when a version is released.

## Product and safety

- Right Here runs on macOS 15 or later, Apple silicon. Keep both the direct and App Store editions usable. Swift 6, strict concurrency.
- Keep planning in RightHereCore pure and deterministic, using injected system facts. Perform side effects in the runtime layer. Finder menus must stay fast, with no network and only the cached config read. Dispatch other work through rh.
- File names and other user-derived values are data. Pass them through arguments or the vetted ShellQuoting module. Never interpolate them into shell or AppleScript source. Reject control characters in text typed into terminals, and validate the working directory in the planner and every terminal adapter. A terminal must receive a folder, since opening a file can execute it.
- Never copy or paraphrase GPL code. Track no private information or credentials. Use the configured GitHub noreply author.
- Keep configuration and CLI contracts clean. Deliberate format and identifier changes are permitted. Avoid deprecated aliases and migration code to keep old shapes working. Verify that compatible upgrades retain existing settings.
- Record the reason, alternatives and evidence for architectural choices in docs/decisions. Verify claims about macOS and filesystems on the real platform. Claim exclusively with rename or O_EXCL (see ProbeMarker). Never use unlink as an exclusive claim on APFS.

## Work safely

- Use RH_NO_UI and an empty login-shell home in CLI tests. Give every test that writes per-user files a trial RH_HOME. Use temporary directories and fake runners/facts. Never let tests act on the installed app, real home or Finder. Test RealHomeGuard without starting a process that would change the real home if the guard were removed.
- Use the product's own launch probe for desktop checks. See [manual checks](docs/development/MANUAL_CHECKS.md) before running it. Do not drive other applications with shell-level Apple events or UI scripting. The only exceptions are `script/desktop_check.sh`, `script/desktop_terminals.sh` and `script/desktop_store.sh`, which move the pointer on a throwaway CI machine and refuse to run anywhere else ([0044](docs/decisions/0044-the-real-finder-in-ci.md)).
- For new config settings, check ConfigTrust and ConfigParity. For user-visible app/menu text, use the string catalog, numbered placeholders, and typed LocalizedMessage constructors. Translate all shipped languages and regenerate with script/compile_localizations.py. CLI and MCP output remains English.
- Use WindowDesign for setup window styles and semantic navigation symbols. Render changed screens from sample data using `script/preview_setup.sh out.png en --demo`. Use --real-controls when changing native controls, and check light and dark appearance.
- Use Sendable across actors. Add a regression test for each fix.
- Run `script/verify_static.sh` before each commit and the tests of what changed (`script/heavy.sh swift test --filter …`). Push to `next` in batches: CI runs the whole gate there, and a red gate is the next thing to fix. Other sessions build on this Mac: start everything heavy through `script/heavy.sh`, and leave `script/verify_all.sh` to a release or a time without CI.
- After changing a protection in [DESIGN.md, section 9](docs/DESIGN.md#9-security), run its mutants in CI (`-f mutations=<commit of the last check>`). Add a mutation for each new protection. Use uv for Python. Commit in small verified steps.
