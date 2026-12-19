# /// script
# requires-python = ">=3.11"
# ///
"""Exercise the actual pinned tools and settings in a disposable checkout."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from swift_style import CACHE, ROOT, tool


class SwiftStyleTests(unittest.TestCase):
    def test_gate_and_opt_in_formatting(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            # A hook may have exported its own Git directory and index.
            env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
            env.update(HOME=directory, GIT_CONFIG_NOSYSTEM="1")
            subprocess.run(["git", "init", "-q"], cwd=root, env=env, check=True)
            for file in [".swiftformat", ".swiftlint.yml", "Tests/.swiftlint.yml",
                         "script/source_files.py", "script/swift_style.py"]:
                (root / file).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / file, root / file)
            for name in ["swiftlint", "swiftformat"]:
                tool(name)
            (root / ".build").mkdir()
            (root / ".build/swift-tools").symlink_to(CACHE, target_is_directory=True)

            def run(*args):
                return subprocess.run([sys.executable, "script/swift_style.py", *args], cwd=root, env=env, text=True,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

            (root / ".gitignore").write_text(".build/\n")
            generated = root / "Sources/RightHereCore/Documentation.generated.swift"
            generated.parent.mkdir(parents=True)
            ignored = 'let unsafe = value!\n\n\n'
            generated.write_text(ignored)
            (root / ".build/Ignored.swift").write_text(ignored)
            (root / "Sources/Alias.swift").symlink_to(generated)
            (root / "Tests/Example.swift").write_text('let sample = value!\n')
            source = root / "Sources/New File.swift"
            invalid = 'let url = URL(string: "https://example.org")!\n\n\nlet count = 1\n'
            source.write_text(invalid)
            result = run()
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("force_unwrapping", result.stdout)
            self.assertIn("consecutiveBlankLines", result.stdout)
            self.assertEqual(source.read_text(), invalid)

            source.write_text(invalid.replace("!", ""))
            result = run("--format")
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn("checked 2 Swift files", result.stdout)
            self.assertEqual(source.read_text(), invalid.replace("!", "").replace("\n\n\n", "\n\n"))
            self.assertEqual(generated.read_text(), ignored)


if __name__ == "__main__":
    unittest.main()
