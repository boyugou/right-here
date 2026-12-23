"""Check the evaluated SwiftPM graph, the planning layer's platform boundary, that one module alone makes network connections, and that CI runs every test target."""

import json
from pathlib import Path
import re
import subprocess
import sys

from swiftui_literals import tokenize

ROOT = Path(__file__).resolve().parent.parent
CORE = "RightHereCore"
RUNTIME_TARGETS = {"RightHereKit", "RightHereMCP", "AppModel", "rh"}
UI_MODULES = {"AppKit", "SwiftUI", "FinderSync"}
# The one module with network code, and what may link it. The Finder extension, the MCP server and the App Store edition say that they have none.
NETWORK = "RightHereUpdates"
NETWORK_USERS = {"rh", "AppModel"}
NETWORK_APP = "RightHere"
NETWORK_MODULES = {"Network", "CFNetwork", "NetworkExtension", "WebKit"}
NETWORK_TYPES = {"URLSession", "URLSessionConfiguration", "URLRequest", "NSURLConnection", "NWConnection", "NWListener", "CFReadStreamCreateForHTTPRequest", "WKWebView"}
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
    for name, target in targets.items():
        if NETWORK in local_dependencies(target, targets) and name not in NETWORK_USERS and target.get("type") != "test":
            problems.append(f"{name} depends on {NETWORK}. Only {', '.join(sorted(NETWORK_USERS))} and the direct app may make network connections.")
    return problems


def project_problems(project: str) -> list[str]:
    """The Xcode targets that link the module with the network code, by the text of project.yml."""
    problems = []
    target = None
    for line in project.splitlines():
        if heading := re.fullmatch(r"  ([A-Za-z]+):", line):
            target = heading.group(1)
        if re.fullmatch(rf"\s+(- )?product: {NETWORK}", line) and target != NETWORK_APP:
            problems.append(f"project.yml: {target} links {NETWORK}. Only {NETWORK_APP} may.")
    return problems


def ci_problems(package: dict, workflow: str) -> list[str]:
    """CI names the test targets one by one, so a new target is run there only when somebody adds it."""
    tests = sorted(target["name"] for target in package["targets"] if target.get("type") == "test")
    return [f"ci.yml never runs {name}. Add `swift test --filter {name}.`" for name in tests if f"--filter {name}." not in workflow]


def network_uses(source: str) -> list[tuple[int, str]]:
    names = [(token.line, token.text) for token in tokenize(source) if token.kind == "id" and token.text in NETWORK_TYPES]
    return sorted(set(names) | set(imports(source, NETWORK_MODULES)))


def imports(source: str, modules: set[str]) -> list[tuple[int, str]]:
    tokens = tokenize(source)
    findings = []
    for index, token in enumerate(tokens[:-1]):
        if token.kind != "id" or token.text != "import":
            continue
        module = index + 1
        if tokens[module].text in IMPORT_KINDS:
            module += 1
        if module < len(tokens) and tokens[module].text in modules:
            findings.append((token.line, tokens[module].text))
    return findings


def ui_imports(source: str) -> list[tuple[int, str]]:
    return imports(source, UI_MODULES)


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
    package["platforms"][0]["version"] = "15.0"
    package["targets"] += [target(NETWORK, []), target("rh", [{"byName": [NETWORK]}])]
    assert not package_problems(package)
    package["targets"].append(target("RightHereMCP", [{"byName": [NETWORK]}]))
    assert len(package_problems(package)) == 1
    linked = f"targets:\n  {NETWORK_APP}:\n    dependencies:\n      - package: P\n        product: {NETWORK}\n"
    assert project_problems(linked) == []
    assert len(project_problems(linked + f"  StoreApp:\n    dependencies:\n      - package: P\n        product: {NETWORK}\n")) == 1
    package["targets"].append({"name": "OneTests", "type": "test", "dependencies": []})
    assert ci_problems(package, "swift test --filter OneTests.\n") == []
    assert len(ci_problems(package, "swift test --filter TwoTests.\n")) == 1
    assert network_uses('import Foundation\nlet text = "URLSession"\n// URLSession\n') == []
    assert network_uses("import Network\nlet session = URLSession.shared") == [(1, "Network"), (2, "URLSession")]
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
    problems += project_problems((ROOT / "project.yml").read_text(encoding="utf-8"))
    problems += ci_problems(package, (ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8"))
    for folder in ("Sources", "Apps"):
        for path in sorted((ROOT / folder).rglob("*.swift")):
            if path.is_symlink() or path.is_relative_to(ROOT / "Sources" / NETWORK):
                continue
            for line, name in network_uses(path.read_text(encoding="utf-8")):
                problems.append(f"{path.relative_to(ROOT)}:{line}: {name}. Network code belongs in {NETWORK}.")
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print("ok: macOS 15 SwiftPM floor, independent planning layer, network code in one module, and every test target in CI")
    return 0


if __name__ == "__main__":
    sys.exit(main())
