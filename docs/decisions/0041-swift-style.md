# 0041. Check Swift safety and formatting before the build

## Decision

Run SwiftLint and SwiftFormat through [one script](../../script/swift_style.py) in the shared static checks.
Normal verification is read-only for sources. Only `./script/swift_style.py --format` edits them, and only
SwiftFormat writes. Keep both utilities out of the app, package dependency graph and Xcode build phases.
Use pinned macOS binaries from upstream releases. Verify the archive before extraction and the binary
before use, including cache hits.

[SwiftLint](../../.swiftlint.yml) checks mistakes such as forced operations, duplicate conditions and
ignored throwing tasks. Literal URL construction gets the same checks as any other optional.
[Tests](../../Tests/.swiftlint.yml) can unwrap fixture values and run the same expression twice to
check determinism. The compiler checks Swift 6 isolation. The project checks its own architecture,
file sizes, localization and launch protections.

[SwiftFormat](../../.swiftformat) owns basic spacing, blank lines and line endings. Keep hand-aligned
arguments, switch cases, test names and multiline sample text intact. Use the same Git inventory for
size and style checks. Include new files before staging, skip generated output and inspect each linked
app source at its original path.

## Evidence and alternatives

On 434 handwritten Swift files at 017c1c9, SwiftLint 0.65.1 with default rules reported 11,377
findings, including 10,520 about line length. It missed production force unwraps by default.
The toolchain's `swift format lint` (6.4.4) reported 10,907 diagnostics even with four-space indentation,
130 columns and the optional forced-operation checks. Its whitespace diagnostics would require broad
changes across toolchains. SwiftFormat 0.64.8 defaults would edit 373 files, including test names.
With the selected whitespace rules it flagged 23 files. After splitting tests, 22 needed whitespace
changes. A second pass made none. No warning baseline is needed.

The review also exposed repeated searches for matching comments during list edits. On the same Mac,
reversing 500 entries with duplicate separators took a median 240 ms before indexing and 4 ms after
(three debug test runs per version). The test checks comment ownership and order, without a timing
threshold. Revisit the rule sets when a concrete missed bug or repeated false alarm warrants it.
