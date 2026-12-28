"""Refuses control styles demonstrated to break the window (ADRs 0029 and 0034).

Value menus use ChoiceMenu's native pop-up, with an optional app icon and the system's own indicator. A hand-drawn indicator in its
label was extracted as the leading image by AppKit (0029); removing the native control instead made the resulting plain-button menu
fail to open in the combined native review (0034). Real-control previews verify AppKit geometry.

Borderless plain buttons still draw whole-row labels grey (0029). The plain-button Menu combination is also refused: .buttonStyle(.plain)
alone is fine for a Button, but not following .menuStyle(.button). An unchecked choice uses a labeled Toggle so its name is clickable.

    uv run script/verify_window_styles.py            the files of the windows of both editions
    uv run script/verify_window_styles.py <folder>   the Swift files of another folder (to try it against an older tree)
"""
import pathlib
import re
import sys

from swiftui_literals import tokenize

ROOT = pathlib.Path(__file__).resolve().parent.parent
WINDOWS = [ROOT / "Apps" / "RightHere", ROOT / "Apps" / "StoreApp"]

# Each pattern with the decision it comes from. A comment that names a style (to say why it is not used) is not a use: the check looks at
# code with the comments taken out.
REFUSED = [
    (re.compile(r"\.menuStyle\(\s*\.button\s*\)\s*\.buttonStyle\(\s*\.plain\s*\)"), "a plain-button menu that did not open in native review (ADR 0034); use ChoiceMenu"),
    (re.compile(r"\.buttonStyle\(\s*\.borderless\s*\)"), "an AppKit button: it drew the words of a whole row grey (ADR 0029, 11); use PlainButton or .plain"),
    (re.compile(r"\bRowCheck\(\s*isOn:\s*false\s*,"), "a detached checkbox for adding a choice: clicking its name did nothing; put the label in AddToListToggle"),
]

COMMENT = re.compile(r"//[^\n]*|/\*.*?\*/", re.DOTALL)

NUMBER = r"[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?![\w.])"
TYPED_VALUE = r"\s*:\s*(?:CGFloat\s*=\s*)?"
PADDING_EDGE = r"(?:\.\w+\s*|\[.*?\]\s*),\s*"
TOKEN_RULES = [
    (re.compile(rf"\bspacing{TYPED_VALUE}{NUMBER}|\bSpacer\s*\(\s*minLength\s*:\s*{NUMBER}"
                rf"|\.padding\s*\(\s*(?:{PADDING_EDGE})?{NUMBER}"), "use WindowSpacing"),
    (re.compile(rf"\bcornerRadius{TYPED_VALUE}{NUMBER}"), "use WindowRadius"),
    (re.compile(rf"\.system\s*\(\s*size\s*:|\bfontSize{TYPED_VALUE}{NUMBER}"), "use a text style or WindowType"),
    (re.compile(r"\.(?:red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|white|black|gray)\b"
                r"|\bColor\s*\(\s*(?:\.[\w]+\s*,\s*)?(?:red|hue|white)\s*:"), "use WindowPalette"),
]


def design_findings(text: str, token_definitions: bool = False) -> list[tuple[int, str]]:
    tokens = tokenize(text)
    issues = []
    for token in tokens:
        if token.kind != "str":
            continue
        pieces = token.text.split(".")
        directions = {"left", "right"}.intersection(pieces)
        if len(directions) == 1 and pieces[0] in {"arrow", "arrowshape", "chevron"}:
            issues.append((token.line, "use a forward or backward symbol for navigation"))
    if not token_definitions:
        # Tokenize first so prose, comments, and diagnostic text cannot be mistaken for code.
        line = 1
        parts = []
        for token in tokens:
            if token.line > line:
                parts.append("\n" * (token.line - line))
                line = token.line
            parts.append(' "" ' if token.kind == "str" else token.text)
            if token.kind == "id":
                parts.append(" ")
        code = "".join(parts)
        for pattern, reason in TOKEN_RULES:
            for match in pattern.finditer(code):
                issues.append((code.count("\n", 0, match.start()) + 1, reason))
    return sorted(issues)


def findings(text: str) -> list[tuple[int, str]]:
    """The line of each refused style in Swift source, with the reason. Comments are blanked, line by line, so the lines still count."""
    code = COMMENT.sub(lambda match: re.sub(r"[^\n]", " ", match.group(0)), text)
    found = []
    for pattern, reason in REFUSED:
        for match in pattern.finditer(code):
            found.append((code.count("\n", 0, match.start()) + 1, f"{match.group(0)} is {reason}"))
    return sorted(found)


def self_test() -> None:
    sample = """
    Menu { choices() } label: { label }
        .menuStyle(.button).buttonStyle(.plain)   // the broken menu
    // .buttonStyle(.borderless) in a comment is not a use
    Button(action: action, label: label)
        .buttonStyle( .borderless )
    Button(action: action, label: label).buttonStyle(.plain)
    RowCheck(isOn: false, label: name) { add() }
    RowCheck(isOn: row.shown, label: name) { changeVisibility() }
    """
    lines = [line for line, _reason in findings(sample)]
    assert lines == [3, 6, 8], f"self test: the check found lines {lines}, not [3, 6, 8]"
    assert findings("Menu {}.menuStyle(.borderlessButton)") == []
    design_sample = """VStack(spacing: 8) { Text("Color.orange") }
.padding(.horizontal, 14)
.overlay(RoundedRectangle(cornerRadius: 5))
.font(.system(size: 12))
.foregroundStyle(Color.orange)
Label(title, systemImage: "arrow.right.circle")
Image(systemName: "chevron.left.forwardslash.chevron.right")
Image(systemName: "arrow.forward.circle")
// Color.orange
.padding([.top, .leading], 8)
let heading = Font.system(size: 21)
var spacing: CGFloat = 8
var fontSize: CGFloat = 12
Spacer(minLength: 8)
"""
    assert [line for line, _ in design_findings(design_sample)] == [1, 2, 3, 4, 5, 6, 10, 11, 12, 13, 14]


def main() -> int:
    self_test()
    folders = [pathlib.Path(sys.argv[1])] if len(sys.argv) > 1 else WINDOWS
    files = []
    for folder in folders:
        found = sorted(folder.glob("*.swift"))
        if not found:
            print(f"error: no Swift files in {folder}", file=sys.stderr)
            return 1
        files += found
    problems = []
    for file in files:
        source = file.read_text(encoding="utf-8")
        for line, reason in findings(source) + design_findings(source, file.name == "WindowDesign.swift"):
            problems.append(f"{file.relative_to(ROOT) if file.is_relative_to(ROOT) else file}:{line}: {reason}")
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print(f"ok: {len(files)} window files checked for control styles, design tokens and directional symbols")
    return 0


if __name__ == "__main__":
    sys.exit(main())
