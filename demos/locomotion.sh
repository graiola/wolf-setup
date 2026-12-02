#!/usr/bin/env bash
set -euo pipefail
robot="${1:-spot}"
if (($#)); then shift; fi
case "$robot" in
  spot|go1|vision60) ;;
  *) echo "Usage: $0 [spot|go1|vision60] [LAUNCH_ARGUMENTS...]" >&2; exit 2 ;;
esac
exec ros2 launch "${robot}_description" controller.launch.xml "$@"
