#!/usr/bin/env python3
"""Check our wording against macOS's own, as shipped on this Mac.

1. The Settings paths the alerts quote: System Settings > Privacy & Security > Automation (`alert.permissionMessage`,
   `refusal.automationDenied`) and > Files & Folders, or Full Disk Access (`refusal.unreadable`). macOS ships those names in
   its own languages (inside System Settings and its Privacy & Security extension), so this reads them and checks each
   translation of those texts and of `alert.openSettings` uses the same words. A name between two separators is the whole
   segment, so a longer stale name ("隐私与安全性" where macOS now says "隐私与安全") does not pass for it. Languages macOS does
   not ship (Bengali, Persian, Marathi, Tamil, Telugu, Urdu) show an English Settings, so their text must quote the English path.
2. The other two Settings paths the app names: where to switch the Finder extension on (General > Login Items & Extensions >
   File Providers, in `app.fixExtensionEnable`, `doctor.fix.extensionEnable` and `app.stepTwoBody`) and where a Quick Action gets its keyboard shortcut
   (Keyboard > Keyboard Shortcuts > Services, in `app.quickActionsBody`). The same rule: the words macOS ships, or the English
   path for a language it does not ship.
3. The Applications folder and the Trash, in the texts that tell a person to move the app (`install.translocated`,
   `install.onAnotherVolume`, `install.inTrash`): Finder's own names, or the English ones for a language macOS does not ship.
4. Three menu items Finder has itself: "Open With" (`group.openWith`), "Show in Finder" (`action.reveal`) and
   "Quick Actions" (`app.quickActionsHeading`, the submenu where they are) read exactly as Finder's own menus do, so ours
   sits comfortably beside them and a person finds the Quick Actions where the window says.

It depends on the macOS version it runs on, so it is not part of verify_all.sh; run it after a macOS update:

    ./script/verify_macos_wording.py
"""
import json
import plistlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FINDER = Path("/System/Library/CoreServices/Finder.app/Contents/Resources")
PANE = Path("/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources")
SETTINGS = Path("/System/Applications/System Settings.app/Contents/Resources")
EXTENSIONS = Path("/System/Library/ExtensionKit/Extensions")
# The categories in the list of extensions. The one named Finder has the Quick Actions, and the Finder extensions are among the File Providers.
CATEGORIES = Path("/System/Library/PrivateFrameworks/ExtensionKitSettings.framework/Versions/A/Resources/Localizable.loctable")
ALIASES = {"pt-BR": ["pt_BR"], "zh-Hans": ["zh_CN"], "zh-Hant": ["zh_TW", "zh_HK"]}
# The texts that quote a path in Privacy & Security: the English path, and the keys of the pane's own table for the names after it.
PRIVACY_PATHS = {
    "alert.permissionMessage": ("System Settings › Privacy & Security › Automation", (("Automation", "AUTOMATION"),)),
    "refusal.automationDenied": ("System Settings › Privacy & Security › Automation", (("Automation", "AUTOMATION"),)),
    "refusal.unreadable": ("System Settings › Privacy & Security › Files & Folders", (("Files & Folders", "FILE_ACCESS_COMBINED"), ("Full Disk Access", "ALL_FILES"))),
}
# What may stand around a name in a path: the quotation marks of the languages, and spaces.
AROUND_A_NAME = "“”„\"'«»「」『』‘’‚ "
# Languages that inflect the app's name inside a sentence (a case ending), so the dictionary form is not
# found as such. Each form below is the name as the sentence or the button correctly writes it.
INFLECTED = {
    "el": ["Ρυθμίσεων συστήματος"],
    "pl": ["Ustawieniach systemowych"],
    "ru": ["Системных настройках"],
    "uk": ["Системних параметрах"],
}


# The words of the other Settings paths in a case ending, as the sentence correctly writes them (by language, then by macOS's label).
INFLECTED_PATHS = {
    # macOS 26 calls the Italian button "Abbreviazioni da tastiera" and macOS 27 "Scorciatoie da tastiera": the text uses the newer one.
    "it": {"Keyboard Shortcuts": ["Scorciatoie da tastiera"]},
    "el": {"System Settings": ["Ρυθμίσεων συστήματος"]},
    "pl": {"System Settings": ["Ustawieniach systemowych"]},
    "ru": {"System Settings": ["Системных настройках"]},
    "uk": {"System Settings": ["Системних параметрах"]},
}


def normalize(text: str) -> str:
    return text.replace("­", "").replace(" ", " ").replace("‏", "")


def lookup(table: dict, language: str, key: str):
    for code in [language] + ALIASES.get(language, []):
        for candidate in (code, code.replace("-", "_")):
            if key in table.get(candidate, {}):
                return table[candidate][key]
    return None


def read_table(path: Path):
    try:
        return plistlib.loads(path.read_bytes())
    except (OSError, ValueError):
        return None


def finder_strings(language: str, name: str):
    for code in [language] + ALIASES.get(language, []):
        for candidate in (code, code.replace("-", "_")):
            path = FINDER / f"{candidate}.lproj" / name
            if path.exists():
                try:
                    return plistlib.loads(path.read_bytes())
                except Exception:
                    return None
    return None


def find_general_pane():
    """The table that names the General pane: its extension is called GeneralSettings on macOS 27 and something else on macOS 26."""
    for path in sorted(EXTENSIONS.glob("*.appex/Contents/Resources/InfoPlist.loctable")):
        table = read_table(path)
        if table and (table.get("en") or {}).get("CFBundleDisplayName") == "General":
            return table
    return None


def settings_path_problems(strings: dict, settings: dict, languages: dict) -> list:
    """The Login Items & Extensions path and the Keyboard Shortcuts path, in the strings that quote them."""
    general = find_general_pane()
    login = read_table(EXTENSIONS / "LoginItems.appex/Contents/Resources/Localizable.loctable")
    categories = read_table(CATEGORIES)
    keyboard_info = read_table(EXTENSIONS / "KeyboardSettings.appex/Contents/Resources/InfoPlist.loctable")
    keyboard = read_table(EXTENSIONS / "KeyboardSettings.appex/Contents/Resources/Localizable.loctable")
    shortcuts = read_table(EXTENSIONS / "KeyboardSettings.appex/Contents/Resources/DefaultShortcutsTable.loctable")
    unreadable = [name for name, table in (
        ("LoginItems.appex/Contents/Resources/Localizable.loctable", login), ("ExtensionKitSettings.framework/Versions/A/Resources/Localizable.loctable", categories),
        ("KeyboardSettings.appex/Contents/Resources/InfoPlist.loctable", keyboard_info), ("KeyboardSettings.appex/Contents/Resources/Localizable.loctable", keyboard),
        ("KeyboardSettings.appex/Contents/Resources/DefaultShortcutsTable.loctable", shortcuts)) if not table]
    if unreadable:
        return [f"cannot read {name} of this macOS" for name in unreadable]
    paths = {
        "app.fixExtensionEnable": ("System Settings › General › Login Items & Extensions › File Providers", (
            ("System Settings", lambda l: lookup(settings, l, "CFBundleDisplayName") or lookup(settings, l, "CFBundleName")),
            *((("General", lambda l: lookup(general, l, "CFBundleDisplayName")),) if general else ()),
            ("Login Items & Extensions", lambda l: lookup(login, l, "Login Items & Extensions")),
            ("File Providers", lambda l: lookup(categories, l, "File Providers")))),
        "app.quickActionsBody": ("System Settings › Keyboard › Keyboard Shortcuts › Services", (
            ("System Settings", lambda l: lookup(settings, l, "CFBundleDisplayName") or lookup(settings, l, "CFBundleName")),
            ("Keyboard", lambda l: lookup(keyboard_info, l, "CFBundleDisplayName")),
            # macOS writes the button "Keyboard Shortcuts…", with its ellipsis (and a different one in zh-Hant).
            ("Keyboard Shortcuts", lambda l: (lookup(keyboard, l, "Keyboard Shortcuts…") or "").rstrip("….⋯")),
            ("Services", lambda l: lookup(shortcuts, l, "Services")))),
    }
    paths["doctor.fix.extensionEnable"] = paths["app.fixExtensionEnable"]
    # Beside the button that opens the page, so it names the entry alone.
    paths["app.stepTwoBody"] = ("File Providers", (("File Providers", lambda l: lookup(categories, l, "File Providers")),))
    problems = []
    for key, (english, parts) in paths.items():
        for language in sorted(languages):
            if language == "en":
                continue
            text = normalize(strings[key]["localizations"][language]["stringUnit"]["value"])
            names = [lookup_name(language) for _, lookup_name in parts]
            if not all(names):
                if english not in text:
                    problems.append(f"{language}: macOS does not ship this language, so {key} should quote the English path")
                continue
            for (label, _), name in zip(parts, names):
                # Case counts: "Cài đặt Hệ thống" and "Ρυθμίσεις Συστήματος" passed a comparison without it while macOS writes "hệ thống" and "συστήματος".
                if normalize(name) not in text and not any(form in text for form in INFLECTED_PATHS.get(language, {}).get(label, [])):
                    problems.append(f"{language}: {key} does not use macOS's word for {label}: {normalize(name)}")
    return problems


# The Finder folders the refusals of Install or Repair name, by the key of the text and Finder's key of the name.
FINDER_FOLDERS = {
    "install.translocated": ("Applications",),
    "install.onAnotherVolume": ("Applications",),
    "install.inTrash": ("Applications", "Trash"),
}
# A name in a sentence may take a case ending ("z Kosza", "из Корзины"), so its last letter is not looked for; these are the forms where
# more of it changes, as the sentence correctly writes them.
INFLECTED_FOLDERS = {"he": {"Trash": ["פח האשפה"]}}


def finder_folder_problems(strings: dict) -> list[str]:
    """Each text that tells a person to move the app names the Applications folder and the Trash as Finder does in that language, or in
    English for a language macOS does not ship."""
    problems = []
    for key, folders in FINDER_FOLDERS.items():
        for language, localization in sorted(strings[key]["localizations"].items()):
            if language == "en":
                continue
            text = normalize(localization["stringUnit"]["value"]).lower()
            names = finder_strings(language, "Localizable.strings") or {}
            for folder in folders:
                name = normalize(names.get(folder, folder)).lower()
                stem = name[:-1] if len(name) >= 4 else name
                forms = [form.lower() for form in INFLECTED_FOLDERS.get(language, {}).get(folder, [])]
                if stem not in text and not any(form in text for form in forms):
                    problems.append(f"{language}: {key} does not name the {folder} folder as Finder does: {name}")
    return problems


def layout() -> int:
    """What the Settings panes' folders hold on this macOS, for when a table is not where `settings_path_problems` looks."""
    print("macOS", subprocess.run(["sw_vers", "-productVersion"], capture_output=True, text=True).stdout.strip())
    for name in ("GeneralSettings", "LoginItems", "KeyboardSettings", "SecurityPrivacyExtension"):
        folder = EXTENSIONS / f"{name}.appex" / "Contents" / "Resources"
        if not folder.exists():
            near = sorted(path.name for path in EXTENSIONS.glob(f"*{name[:8]}*"))
            print(f"{name}.appex: no Resources folder; extensions named alike: {near}")
            continue
        entries = sorted(path.name for path in folder.iterdir() if path.suffix in (".loctable", ".strings", ".plist") or path.name == "en.lproj")
        print(f"{name}.appex: {entries}")
    return 0


def main() -> int:
    if "--layout" in sys.argv[1:]:
        return layout()
    try:
        pane_info = plistlib.loads((PANE / "InfoPlist.loctable").read_bytes())
        pane_loc = plistlib.loads((PANE / "Localizable.loctable").read_bytes())
        settings = plistlib.loads((SETTINGS / "InfoPlist.loctable").read_bytes())
    except OSError as error:
        print(f"cannot read macOS's resources: {error}", file=sys.stderr)
        return 2
    strings = json.loads((ROOT / "Localization" / "Localizable.xcstrings").read_text(encoding="utf-8"))["strings"]
    message = strings["alert.permissionMessage"]["localizations"]
    button = strings["alert.openSettings"]["localizations"]
    problems = []
    for key, (english_path, after) in PRIVACY_PATHS.items():
        localizations = strings[key]["localizations"]
        for language in sorted(localizations):
            if language == "en":
                continue
            text = normalize(localizations[language]["stringUnit"]["value"])
            names = (
                lookup(settings, language, "CFBundleDisplayName") or lookup(settings, language, "CFBundleName"),
                lookup(pane_info, language, "CFBundleDisplayName"),
                *(lookup(pane_loc, language, table_key) for _, table_key in after),
            )
            if not all(names):
                if english_path not in text or not all(label in text for label, _ in after):
                    problems.append(f"{language}: macOS does not ship this language, so {key} should quote the English path")
                continue
            def uses(name: str, where: str) -> bool:
                return normalize(name) in where or any(form in where for form in INFLECTED.get(language, []))
            for label, name in zip(("System Settings", "Privacy & Security", *(label for label, _ in after)), names):
                if not uses(name, text):
                    problems.append(f"{language}: {key} does not use macOS's word for {label}: {name}")
            between = [segment.strip(AROUND_A_NAME) for segment in text.split("›")[1:-1]]
            if between != [normalize(names[1])]:
                problems.append(f"{language}: {key} has {between} between the separators, where macOS says {normalize(names[1])!r}")
            if key == "alert.permissionMessage" and not uses(names[0], normalize(button[language]["stringUnit"]["value"])):
                problems.append(f"{language}: alert.openSettings does not use macOS's name for the app: {names[0]}")
    problems += settings_path_problems(strings, settings, message)
    finder_checked = 0
    for language in sorted(message):
        if language == "en":
            continue
        merged = finder_strings(language, "LocalizableMerged.strings")
        services = finder_strings(language, "ServicesMenu.strings")
        if not merged:
            continue
        finder_checked += 1
        open_with = normalize(strings["group.openWith"]["localizations"][language]["stringUnit"]["value"])
        if normalize(merged.get("N152", open_with)) != open_with:
            problems.append(f"{language}: group.openWith is {open_with!r} but Finder's Open With is {normalize(merged['N152'])!r}")
        reveal = normalize(strings["action.reveal"]["localizations"][language]["stringUnit"]["value"])
        theirs = normalize((services or {}).get("Finder/Reveal", "/" + reveal).split("/")[-1])
        if theirs != reveal:
            problems.append(f"{language}: action.reveal is {reveal!r} but Finder's Show in Finder is {theirs!r}")
        # The submenu where the Quick Actions are: the window's heading and its check name them as Finder does, so a person finds them there.
        quick = normalize(strings["app.quickActionsHeading"]["localizations"][language]["stringUnit"]["value"])
        if normalize(merged.get("QK1", quick)) != quick:
            problems.append(f"{language}: app.quickActionsHeading is {quick!r} but Finder's Quick Actions is {normalize(merged['QK1'])!r}")
    problems += finder_folder_problems(strings)
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print(f"ok: the Settings paths of the permission alert and the two refusals that name one use macOS's own wording in {sum(1 for l in message if l != 'en')} languages; "
          f"Open With, Show in Finder and Quick Actions match Finder's in {finder_checked}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
