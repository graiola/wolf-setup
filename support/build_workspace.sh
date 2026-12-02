#!/usr/bin/env bash
# Build the selected targets; colcon discovers and orders their real dependencies.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() { echo "Usage: $0 --workspace PATH [--distro jazzy] [--with-planner] [--fetch-solver-deps] [--numerical-prefix PATH] [--test] [--dry-run]"; }
workspace=""
with_planner=false
fetch_solver=false
numerical_prefix=""
run_tests=false
while (($#)); do
  case "$1" in
    --workspace|--distro|--numerical-prefix)
      wolf_value "$@"
      if [[ "$1" == --workspace ]]; then workspace="$2"; elif [[ "$1" == --numerical-prefix ]]; then numerical_prefix="$2"; else wolf_distro "$2"; fi
      shift 2 ;;
    --with-planner) with_planner=true; shift ;;
    --fetch-solver-deps) fetch_solver=true; shift ;;
    --test) run_tests=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
[[ -n "$workspace" && -d "$workspace/src" ]] || wolf_die "An existing workspace with src/ is required."
[[ "${ROS_VERSION:-2}" == 2 ]] || wolf_die "Use a clean ROS 2 shell."
[[ -z "${ROS_DISTRO:-}" || "$ROS_DISTRO" == jazzy ]] || wolf_die "Use a clean Jazzy shell."
[[ "$fetch_solver" == false || "$with_planner" == true ]] || wolf_die "Dependency fetching requires --with-planner."
if [[ "$WOLF_DRY_RUN" != true ]]; then wolf_source_ros; fi
if [[ -n "$numerical_prefix" ]]; then
  [[ "$numerical_prefix" == /* && "$numerical_prefix" != / ]] || wolf_die "Numerical prefix must be an absolute non-root path."
  if [[ "$WOLF_DRY_RUN" != true ]]; then
    [[ -d "$numerical_prefix" ]] || wolf_die "Numerical prefix missing; use install.sh --with-planner --fetch-solver-deps or install the documented numerical dependencies."
  fi
  # Also support a pre-provisioned coherent prefix without a generated setup file.
  export CMAKE_PREFIX_PATH="$numerical_prefix${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
  export LD_LIBRARY_PATH="$numerical_prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export PKG_CONFIG_PATH="$numerical_prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
fi
cd -- "$workspace"
mapfile -t targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/wolf_list.txt")
if [[ "$with_planner" == true ]]; then
  mapfile -t planner_targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/planner_list.txt")
  targets+=("${planner_targets[@]}")
fi
wolf_run colcon list --base-paths src
wolf_run colcon build --base-paths src --packages-up-to "${targets[@]}" \
  --cmake-args -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON \
  "-DWOLF_PLANNER_MPC_FETCH_QP_DEPS=$([[ "$fetch_solver" == true ]] && echo ON || echo OFF)"
if [[ "$run_tests" == true ]]; then
  wolf_run colcon test --packages-up-to "${targets[@]}" --return-code-on-test-failure
  wolf_run colcon test-result --verbose
fi
