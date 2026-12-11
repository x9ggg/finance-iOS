#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
chmod +x "$repo_root/Scripts/pre-commit"
ln -sf "../../Scripts/pre-commit" "$repo_root/.git/hooks/pre-commit"
echo "Installed .git/hooks/pre-commit -> ../../Scripts/pre-commit"
