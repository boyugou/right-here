#!/usr/bin/env bash
# Run source checks before compiling or starting a test process.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[[ -f AGENTS.md && -L CLAUDE.md && "$(readlink CLAUDE.md)" == AGENTS.md ]] || {
    echo "error: keep AGENTS.md as the source of CLAUDE.md" >&2
    exit 1
}

uv run script/verify_package_contract.py
uv run script/swift_style.py
uv run script/test_swift_style.py
uv run script/verify_localizations.py
uv run script/verify_window_styles.py
uv run script/verify_file_sizes.py
uv run script/compile_docs.py --check
uv run script/verify_docs.py --links-only
uv run script/setup_evaluation.py check
uv run script/verify_version.py
uv run script/test_publish_site_release.py
uv run script/test_verify_testflight.py
uv run script/verify_store_signature.py --check
uv run script/test_mutation_check.py
uv run script/mutation_check.py --check
./script/verify_public_safety.sh
