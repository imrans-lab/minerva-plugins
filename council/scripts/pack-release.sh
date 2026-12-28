#!/usr/bin/env bash
# Assemble a marketplace archive or print its name without building it.
set -euo pipefail
exec "${PYTHON:-python3}" "$(dirname "${BASH_SOURCE[0]}")/pack_release.py" "$@"
