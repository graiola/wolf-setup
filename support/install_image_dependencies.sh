#!/usr/bin/env bash
# Install Ubuntu/ROS dependencies inside a Docker build stage, never WoLF binaries.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() {
  echo "Usage: $0 --stage runtime|build [--dry-run] (internal Docker helper)"
}
stage=""
while (($#)); do
  case "$1" in
    --stage) wolf_value "$@"; stage="$2"; shift 2 ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
[[ "$stage" == runtime || "$stage" == build ]] || wolf_die "Stage must be runtime or build."
wolf_platform
if [[ "$WOLF_DRY_RUN" != true ]]; then
  ((EUID == 0)) || wolf_die "Image dependencies must be installed as root in the builder."
  [[ -r /opt/ros/jazzy/setup.bash ]] || wolf_die "Start from the ROS 2 Jazzy image."
fi
mapfile -t packages < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/${stage}_sys_deps_list.txt")
mapfile -t ros_packages < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/${stage}_ros_deps_list.txt")
for package in "${ros_packages[@]}"; do packages+=("ros-jazzy-$package"); done
wolf_run apt-get update
wolf_run apt-get install -y --no-install-recommends "${packages[@]}"
if [[ "$stage" == build ]]; then
  if [[ ! -r /etc/ros/rosdep/sources.list.d/20-default.list ]]; then wolf_run rosdep init; fi
  wolf_run rosdep update --rosdistro jazzy
fi
