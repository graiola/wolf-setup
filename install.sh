#!/usr/bin/env bash
# Install one coherent ROS 2 toolchain and a coordinated WoLF source checkout.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/support/common.sh"
usage() {
  cat <<EOF
Usage: $0 [--install base|app|all] [--workspace PATH] [--branch REF]
          [--ros jazzy] [--controller-only] [--offline] [--numerical-prefix PATH]
          [--dependency-cache PATH] [--dry-run]
Default: controller + MPC, all dependencies, Jazzy, master, ~/wolf_ws.
Existing checkouts are reused unchanged. No robot is launched or activated.
Offline mode requires installed system/ROS dependencies and existing sources.
Legacy --with-planner/--fetch-solver-deps are accepted, but no longer required.
EOF
}
mode=all
workspace="${HOME}/wolf_ws"
revision=master
distro=jazzy
wolf_build_defaults
while (($#)); do
  case "$1" in
    -i|--install|-b|--branch|-r|--ros|-w|--workspace|--numerical-prefix|--dependency-cache)
      wolf_value "$@"
      case "$1" in
        -i|--install) mode="$2" ;; -b|--branch) revision="$2" ;;
        -r|--ros) distro="$2" ;; -w|--workspace) workspace="$2" ;;
        --numerical-prefix) numerical_prefix="$2" ;;
        --dependency-cache) dependency_cache="$2" ;;
      esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    --offline) offline=true; shift ;;
    --with-planner) explicit_planner=true; shift ;;
    --fetch-solver-deps) explicit_fetch=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
wolf_distro "$distro"
[[ "$mode" =~ ^(base|app|all)$ ]] || wolf_die "Install mode must be base, app or all."
wolf_absolute_path "Workspace" "$workspace"
wolf_validate_build_options
[[ "$revision" != -* && "$revision" != *[[:space:]]* ]] || wolf_die "Invalid branch/tag name."
[[ "$offline" != true || "$mode" != base ]] || wolf_die "--offline cannot install base packages; provision them on the connected host first."
wolf_platform

install_base() {
  wolf_root apt-get update
  wolf_root apt-get install -y --no-install-recommends ca-certificates curl gnupg software-properties-common
  wolf_root add-apt-repository -y universe
  if [[ ! -r /opt/ros/jazzy/setup.bash ]]; then
    # The ROS-maintained key is downloaded as data; no remote script is sourced.
    wolf_root install -d /usr/share/keyrings
    wolf_root curl -fsSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key -o /usr/share/keyrings/ros-archive-keyring.gpg
    local source_line="deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] https://packages.ros.org/ros2/ubuntu noble main"
    if [[ "$WOLF_DRY_RUN" == true ]]; then
      printf 'Write ROS 2 apt source: %s\n' "$source_line"
    else
      printf '%s\n' "$source_line" | { if ((EUID == 0)); then tee /etc/apt/sources.list.d/wolf-ros2.list; else sudo tee /etc/apt/sources.list.d/wolf-ros2.list; fi; } >/dev/null
    fi
  fi
  wolf_root apt-get update
  local packages=() ros_packages=()
  mapfile -t packages < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/sys_deps_list.txt")
  mapfile -t ros_packages < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/ros_deps_list.txt")
  for package in "${ros_packages[@]}"; do packages+=("ros-jazzy-$package"); done
  wolf_root apt-get install -y --no-install-recommends "${packages[@]}"
  if [[ ! -f /etc/ros/rosdep/sources.list.d/20-default.list ]]; then wolf_root rosdep init; fi
  wolf_run rosdep update --rosdistro jazzy
}

install_app() {
  local source_root="$workspace/src/wolf"
  if [[ -e "$source_root" ]]; then
    [[ -d "$source_root/.git" || -f "$source_root/.git" ]] || wolf_die "$source_root exists but is not a Git checkout."
    [[ -f "$source_root/.gitmodules" ]] || wolf_die "$source_root is not a WoLF source workspace."
    local submodule_status
    submodule_status=$(git -C "$source_root" submodule status --recursive) || wolf_die "Cannot read submodule state."
    while IFS= read -r status; do
      case "$status" in
        [-+U]*) wolf_die "Submodule pins are not synchronized. Review them and run git submodule update --init --recursive yourself." ;;
      esac
    done <<< "$submodule_status"
    echo "Reusing $source_root at its current revision."
  else
    [[ "$offline" == false ]] || wolf_die "Offline installation requires an existing pinned WoLF checkout at $source_root."
    wolf_run mkdir -p -- "$workspace/src"
    wolf_run git clone --branch "$revision" --recurse-submodules https://github.com/graiola/wolf.git "$source_root"
  fi
  if [[ "$WOLF_DRY_RUN" != true ]]; then wolf_source_ros; fi
  local targets=() package_paths=() rosdep_arguments=() package_listing
  mapfile -t targets < <(wolf_packages "$WOLF_SETUP_ROOT/config/jazzy/wolf_list.txt")
  if [[ "$with_planner" == true ]]; then
    targets+=(wolf_planner)
    [[ -n "$numerical_prefix" ]] || numerical_prefix="$workspace/numerical"
    rosdep_arguments+=(--skip-keys "pinocchio hpp-fcl")
  fi
  if [[ "$WOLF_DRY_RUN" == true ]]; then
    wolf_run colcon list --base-paths "$source_root" --packages-up-to "${targets[@]}" --paths-only
    package_paths=("<selected-package-paths>")
  else
    package_listing=$(colcon list --base-paths "$source_root" --packages-up-to "${targets[@]}" --paths-only) || wolf_die "ROS 2 package discovery failed."
    [[ -n "$package_listing" ]] || wolf_die "No selected ROS 2 packages were discovered."
    mapfile -t package_paths <<< "$package_listing"
  fi
  if [[ "$offline" == true ]]; then
    wolf_run rosdep check --from-paths "${package_paths[@]}" --ignore-src --rosdistro jazzy "${rosdep_arguments[@]}"
  else
    wolf_run rosdep install --from-paths "${package_paths[@]}" --ignore-src --rosdistro jazzy -y "${rosdep_arguments[@]}"
  fi
  local arguments=(--workspace "$workspace")
  if [[ "$with_planner" == true ]]; then arguments+=(--numerical-prefix "$numerical_prefix"); else arguments+=(--controller-only); fi
  [[ "$offline" == false ]] || arguments+=(--offline)
  [[ -z "$dependency_cache" ]] || arguments+=(--dependency-cache "$dependency_cache")
  wolf_run "$WOLF_SETUP_ROOT/support/build_workspace.sh" "${arguments[@]}"
  printf 'Source %q in a new shell to use the workspace.\n' "$workspace/install/setup.bash"
}

if [[ "$mode" != app && "$offline" != true ]]; then install_base; fi
if [[ "$mode" != base ]]; then install_app; fi
