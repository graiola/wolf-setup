#!/usr/bin/env bash
# The supported delivery is a compiled Docker image; do not install WoLF on the host.
set -euo pipefail
exec "$(dirname -- "${BASH_SOURCE[0]}")/support/build_docker.sh" "$@"
