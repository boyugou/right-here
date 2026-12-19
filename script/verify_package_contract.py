"""Check the evaluated SwiftPM graph and the planning layer's platform boundary."""

import json
from pathlib import Path
import subprocess
import sys

from swiftui_literals import tokenize

ROOT = Path(__file__).resolve().parent.parent
CORE = "RightHereCore"
RUNTIME_TARGETS = {"RightHereKit", "RightHereMCP", "AppModel", "rh"}
UI_MODULES = {"AppKit", "SwiftUI", "FinderSync"}
IMPORT_KINDS = {"typealias", "struct", "class", "enum", "protocol", "let", "var", "func"}


def local_dependencies(target: dict, targets: dict) -> set[str]:
    names = set()
    for dependency in target["dependencies"]:
        for kind in ("byName", "target"):
            if kind in dependency and dependency[kind][0] in targets:
                names.add(dependency[kind][0])
    return names


def package_problems(package: dict) -> list[str]:
    problems = []
    floors = {platform["platformName"]: platform["version"] for platform in package["platforms"]}
    if floors != {"macos": "15.0"}:
        problems.append("Package.swift must support macOS 15.0.")
    targets = {target["name"]: target for target in package["targets"]}
    if CORE not in targets:
        return problems + [f"Package.swift is missing {CORE}."]
    seen = set()
    pending = [CORE]
    while pending:
        name = pending.pop()
        if name in seen:
            continue
        seen.add(name)
        pending.extend(local_dependencies(targets[name], targets) - seen)
    for name in sorted(seen & RUNTIME_TARGETS):
        problems.append(f"{CORE} depends on runtime target {name}. Keep the planning layer independent.")
    return problems


def ui_imports(source: str) -> list[tuple[int, str]]:
    tokens = tokenize(source)
    findings = []
    for index, token in enumerate(tokens[:-1]):
        if token.kind != "id" or token.text != "import":
            continue
        module = index + 1
        if tokens[module].text in IMPORT_KINDS:
            module += 1
        if module < len(tokens) and tokens[module].text in UI_MODULES:
            findings.append((token.line, tokens[module].text))
    return findings


def self_test() -> None:
    def target(name: str, dependencies: list[dict]) -> dict:
        return {"name": name, "dependencies": dependencies}

    package = {
        "platforms": [{"platformName": "macos", "version": "15.0"}],
        "targets": [
            target(CORE, [{"product": ["TOMLDecoder", "TOMLDecoder"]}]),
            target("RightHereKit", [{"byName": [CORE]}]),
            target("Helpers", [{"target": ["RightHereKit"]}]),
        ],
    }
    assert not package_problems(package)
    package["targets"][0]["dependencies"].append({"byName": ["Helpers"]})
    assert package_problems(package) == [f"{CORE} depends on runtime target RightHereKit. Keep the planning layer independent."]
    package["targets"][0]["dependencies"].pop()
    package["platforms"][0]["version"] = "26.0"
    assert package_problems(package) == ["Package.swift must support macOS 15.0."]
    assert ui_imports('import Foundation\n// import AppKit\nlet text = "import SwiftUI"\n') == []
    assert ui_imports("@testable import AppKit\nimport class SwiftUI.View\n#if os(macOS)\nimport FinderSync\n#endif") == [
        (1, "AppKit"), (2, "SwiftUI"), (4, "FinderSync")
    ]


def main() -> int:
    self_test()
    package = json.loads(subprocess.check_output(["swift", "package", "dump-package"], cwd=ROOT))
    problems = package_problems(package)
    for path in sorted((ROOT / "Sources" / CORE).rglob("*.swift")):
        for line, module in ui_imports(path.read_text(encoding="utf-8")):
            problems.append(f"{path.relative_to(ROOT)}:{line}: move {module} integration to the runtime layer.")
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print("ok: macOS 15 SwiftPM floor and independent planning layer")
    return 0


if __name__ == "__main__":
    sys.exit(main())
