#!/usr/bin/env bash
# Shared validation and command execution for the supported setup tuple.
set -euo pipefail
WOLF_SETUP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WOLF_DRY_RUN=false

wolf_die() { echo "wolf-setup: $*" >&2; exit 2; }
wolf_value() { (($# >= 2)) && [[ -n "$2" ]] || wolf_die "Missing value for $1"; }
wolf_distro() { [[ "$1" == jazzy ]] || wolf_die "Only ROS 2 Jazzy is supported."; }
wolf_platform() {
  [[ "$WOLF_DRY_RUN" == true ]] && return
  # shellcheck disable=SC1091
  source /etc/os-release
  [[ "${ID:-}" == ubuntu && "${VERSION_CODENAME:-}" == noble ]] ||
    wolf_die "Use Ubuntu 24.04 (Noble), or the provided Jazzy container."
}
wolf_run() {
  if [[ "$WOLF_DRY_RUN" == true ]]; then printf '%q ' "$@"; printf '\n'; else "$@"; fi
}
wolf_root() {
  if ((EUID == 0)); then wolf_run "$@"; else wolf_run sudo -- "$@"; fi
}
wolf_packages() {
  # Blank lines and inline comments are accepted; never execute list contents.
  sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$1"
}
wolf_source_ros() {
  [[ "${ROS_VERSION:-2}" == 2 && ( -z "${ROS_DISTRO:-}" || "$ROS_DISTRO" == jazzy ) ]] || wolf_die "Use a clean ROS 2 Jazzy shell."
  [[ -r /opt/ros/jazzy/setup.bash ]] || wolf_die "Install/source ROS 2 Jazzy first."
  set +u
  # shellcheck disable=SC1091
  source /opt/ros/jazzy/setup.bash
  set -u
}
