#!/usr/bin/env bash
# Builder-stage source preparation. Compilation remains owned by build_workspace.sh.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() {
  cat <<EOF
Usage: $0 --workspace PATH [--branch REF] [--controller-only] [--offline] [--dry-run]
Internal Docker builder helper. Reuse an exact clean source graph, or clone a
public branch/tag. System/ROS dependencies must already be in the builder image.
EOF
}
workspace=""
revision=master
wolf_build_defaults
while (($#)); do
  case "$1" in
    --workspace|--branch)
      wolf_value "$@"
      case "$1" in --workspace) workspace="$2" ;; --branch) revision="$2" ;; esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    --offline) offline=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
wolf_absolute_path "Workspace" "$workspace"
wolf_validate_build_options
[[ "$revision" != -* && "$revision" != *[[:space:]]* ]] || wolf_die "Invalid branch/tag name."
source_root="$workspace/src/wolf"
if [[ -e "$source_root" ]]; then
  wolf_validate_source "$source_root"
  printf 'Reusing clean WoLF source at %s\n' "$(git -C "$source_root" rev-parse HEAD)"
else
  [[ "$offline" == false ]] || wolf_die "Offline builds require an existing pinned WoLF checkout."
  wolf_run mkdir -p "$workspace/src"
  wolf_run git clone --branch "$revision" --recurse-submodules https://github.com/graiola/wolf.git "$source_root"
  if [[ "$WOLF_DRY_RUN" != true ]]; then wolf_validate_source "$source_root"; fi
fi
if [[ "$WOLF_DRY_RUN" != true ]]; then wolf_source_ros; fi
mapfile -t targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/wolf_list.txt")
rosdep_arguments=()
build_arguments=(--workspace "$workspace")
if [[ "$with_planner" == true ]]; then
  mapfile -t planner_targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/planner_list.txt")
  targets+=("${planner_targets[@]}")
  rosdep_arguments+=(--skip-keys "pinocchio hpp-fcl")
else
  build_arguments+=(--controller-only)
fi
if [[ "$WOLF_DRY_RUN" == true ]]; then
  wolf_run colcon list --base-paths "$source_root" --packages-up-to "${targets[@]}" --paths-only
  package_paths=("<selected-package-paths>")
else
  package_listing=$(colcon list --base-paths "$source_root" --packages-up-to "${targets[@]}" --paths-only) ||
    wolf_die "ROS 2 package discovery failed."
  [[ -n "$package_listing" ]] || wolf_die "No selected ROS 2 packages were discovered."
  mapfile -t package_paths <<< "$package_listing"
fi
# Dependency images own apt installation. Checking here also prevents an online
# builder from silently introducing libraries absent from the runtime base.
wolf_run rosdep check --from-paths "${package_paths[@]}" --ignore-src --rosdistro jazzy "${rosdep_arguments[@]}"
[[ "$offline" == false ]] || build_arguments+=(--offline)
wolf_run "$WOLF_SETUP_ROOT/support/build_workspace.sh" "${build_arguments[@]}"
