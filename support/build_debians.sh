#!/usr/bin/env bash
# Retained entry point for explicit, non-destructive ROS 2 package creation.
set -euo pipefail
exec "$(dirname -- "${BASH_SOURCE[0]}")/debianize_ros2.sh" "$@"
