#!/usr/bin/env bash
# The complete planner/controller build uses the same workspace path and rules.
set -euo pipefail
exec "$(dirname -- "${BASH_SOURCE[0]}")/build_workspace.sh" --with-planner "$@"
