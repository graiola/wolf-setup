#!/usr/bin/env bash
# Shared validation and command execution for the supported setup tuple.
set -euo pipefail
WOLF_SETUP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WOLF_DRY_RUN=false

wolf_die() { echo "wolf-setup: $*" >&2; exit 2; }
wolf_value() { (($# >= 2)) && [[ -n "$2" && "$2" != -* ]] || wolf_die "Missing value for $1"; }
wolf_distro() { [[ "$1" == jazzy ]] || wolf_die "Only ROS 2 Jazzy is supported."; }
wolf_absolute_path() {
  [[ "$2" == /* && "$2" != / ]] || wolf_die "$1 must be an absolute non-root path."
}
wolf_build_defaults() {
  with_planner=true
  controller_only=false
  explicit_planner=false
  explicit_fetch=false
  offline=false
  numerical_prefix=""
  dependency_cache=""
}
wolf_validate_build_options() {
  [[ "$controller_only" != true || "$explicit_planner" != true ]] ||
    wolf_die "Choose the default paired build or --controller-only, not both."
  [[ "$explicit_fetch" != true || ( "$offline" != true && "$controller_only" != true ) ]] ||
    wolf_die "--fetch-solver-deps conflicts with --offline and --controller-only."
  if [[ "$controller_only" == true ]]; then
    [[ -z "$numerical_prefix" && -z "$dependency_cache" ]] ||
      wolf_die "Numerical prefix/cache options require the paired planner build."
    with_planner=false
  fi
  [[ -z "$numerical_prefix" ]] || wolf_absolute_path "Numerical prefix" "$numerical_prefix"
  [[ -z "$dependency_cache" ]] || wolf_absolute_path "Dependency cache" "$dependency_cache"
}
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
wolf_validate_source() {
  local source=$1 submodules status
  [[ -d "$source/.git" && -r "$source/.gitmodules" ]] ||
    wolf_die "--source requires a standalone WoLF clone with its own .git/ directory, not an external Git worktree."
  submodules=$(git -C "$source" submodule status --recursive) || wolf_die "Cannot read WoLF submodule pins."
  [[ ! "$submodules" =~ (^|$'\n')[-+U] ]] ||
    wolf_die "Submodule pins are not synchronized; initialize the exact pinned graph before building."
  status=$(git -C "$source" status --porcelain --untracked-files=normal --ignore-submodules=none) ||
    wolf_die "Cannot verify source checkout cleanliness."
  [[ -z "$status" ]] ||
    wolf_die "Source checkout contains local changes; commit or use a clean clone before building an image."
}
wolf_source_ros() {
  [[ "${ROS_VERSION:-2}" == 2 && ( -z "${ROS_DISTRO:-}" || "$ROS_DISTRO" == jazzy ) ]] || wolf_die "Use a clean ROS 2 Jazzy shell."
  [[ -r /opt/ros/jazzy/setup.bash ]] || wolf_die "Install/source ROS 2 Jazzy first."
  set +u
  # shellcheck disable=SC1091
  source /opt/ros/jazzy/setup.bash
  set -u
}
