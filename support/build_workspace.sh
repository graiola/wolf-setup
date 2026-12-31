#!/usr/bin/env bash
# Build the selected targets; colcon discovers and orders their real dependencies.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() {
  cat <<EOF
Usage: $0 --workspace PATH [--distro jazzy] [--controller-only] [--offline]
          [--numerical-prefix PATH] [--dependency-cache PATH] [--test] [--dry-run]
Build controller + MPC by default. Offline builds never download dependencies.
--with-planner and --fetch-solver-deps are accepted aliases for the default build.
EOF
}
workspace=""
wolf_build_defaults
run_tests=false
while (($#)); do
  case "$1" in
    --workspace|--distro|--numerical-prefix|--dependency-cache)
      wolf_value "$@"
      case "$1" in
        --workspace) workspace="$2" ;; --distro) wolf_distro "$2" ;;
        --numerical-prefix) numerical_prefix="$2" ;; --dependency-cache) dependency_cache="$2" ;;
      esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    --offline) offline=true; shift ;;
    --with-planner) explicit_planner=true; shift ;;
    --fetch-solver-deps) explicit_fetch=true; shift ;;
    --test) run_tests=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
wolf_absolute_path "Workspace" "$workspace"
[[ -d "$workspace/src" ]] || wolf_die "An existing workspace with src/ is required."
wolf_validate_build_options
[[ "${ROS_VERSION:-2}" == 2 ]] || wolf_die "Use a clean ROS 2 shell."
[[ -z "${ROS_DISTRO:-}" || "$ROS_DISTRO" == jazzy ]] || wolf_die "Use a clean Jazzy shell."
if [[ "$WOLF_DRY_RUN" != true ]]; then wolf_source_ros; fi
cmake_arguments=(-DCMAKE_BUILD_TYPE=Release "-DBUILD_TESTING=$([[ "$run_tests" == true ]] && echo ON || echo OFF)")
if [[ "$with_planner" == true ]]; then
  [[ -n "$numerical_prefix" ]] || numerical_prefix="$workspace/numerical"
  [[ -n "$dependency_cache" ]] || dependency_cache="$workspace/.cache/wolf"
  planner_source="$workspace/src/wolf/wolf_planner/wolf_planner_mpc"
  if [[ "$WOLF_DRY_RUN" != true ]]; then
    planner_source=$(colcon list --base-paths "$workspace/src" --packages-select wolf_planner_mpc --paths-only) ||
      wolf_die "Cannot discover wolf_planner_mpc in this workspace."
    [[ -n "$planner_source" && "$planner_source" != *$'\n'* && -f "$planner_source/CMakeLists.txt" ]] ||
      wolf_die "Exactly one wolf_planner_mpc source package is required for the paired build."
    planner_source=$(cd -- "$planner_source" && pwd)
    grep -q 'WOLF_PLANNER_MPC_NUMERICAL_PREFIX' "$planner_source/CMakeLists.txt" ||
      wolf_die "The selected planner predates the normal runtime environment hook. Review/update its coordinated pins, or use --controller-only."
  fi
  # A pre-provisioned prefix is reused; missing dependencies are built by their
  # owning installer. Its cache remains separate from the installed runtime.
  if [[ ! -r "$numerical_prefix/setup.bash" || ! -r "$numerical_prefix/lib/libpinocchio.so" ||
        ! -r "$numerical_prefix/lib/libhpp-fcl.so" ]]; then
    dependency_arguments=(--prefix "$numerical_prefix" --build-root "$dependency_cache/numerical")
    [[ "$offline" == true ]] || dependency_arguments+=(--fetch)
    wolf_run "$planner_source/tools/install_numerical_dependencies.sh" "${dependency_arguments[@]}"
  fi
  if [[ "$WOLF_DRY_RUN" != true ]]; then
    [[ -r "$numerical_prefix/setup.bash" ]] || wolf_die "Numerical installer did not produce setup.bash."
    set +u
    # shellcheck disable=SC1090
    source "$numerical_prefix/setup.bash"
    set -u
  fi
  wolf_run python3 "$WOLF_SETUP_ROOT/support/check_qp_cache.py" \
    --declaration "$planner_source/cmake/qp_dependencies.cmake" --cache "$dependency_cache/qp"
  cmake_arguments+=("-DWOLF_PLANNER_MPC_NUMERICAL_PREFIX=$numerical_prefix"
    "-DWOLF_PLANNER_MPC_BUILD_TESTS=$([[ "$run_tests" == true ]] && echo ON || echo OFF)"
    -DWOLF_PLANNER_MPC_FETCH_QP_DEPS=ON "-DFETCHCONTENT_BASE_DIR=$dependency_cache/qp"
    "-DFETCHCONTENT_FULLY_DISCONNECTED=$([[ "$offline" == true ]] && echo ON || echo OFF)")
fi
cd -- "$workspace"
mapfile -t targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/wolf_list.txt")
if [[ "$with_planner" == true ]]; then
  mapfile -t planner_targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/planner_list.txt")
  targets+=("${planner_targets[@]}")
fi
wolf_run colcon list --base-paths src
wolf_run colcon build --base-paths src --packages-up-to "${targets[@]}" \
  --cmake-args "${cmake_arguments[@]}"
if [[ "$run_tests" == true ]]; then
  wolf_run colcon test --packages-up-to "${targets[@]}" --return-code-on-test-failure
  wolf_run colcon test-result --verbose
fi
printf 'Source %q in a new shell to use the complete workspace environment.\n' "$workspace/install/setup.bash"
