#!/usr/bin/env bash
# Verify the installed image closure without launching a controller or planner.
# This standalone helper is shared with Tactix's final Nav2 image build stage.
set -euo pipefail
fail() { printf 'wolf-runtime: %s\n' "$*" >&2; exit 2; }
usage() {
  cat <<EOF
Usage: $0 --install PATH --numerical-prefix PATH [--controller-only] [--robot NAME]...
Check installed ROS 2 artifacts, selected robot launches and ELF dependencies.
Paired builds also check both planner plugins, numerical libraries and model-codegen.
By default verify Spot, Go1 and Vision60; --robot selects a subset for consumers.
Select --robot spot-kinova to expand the installed arm model and check its assets.
Accepts both merged and isolated colcon install layouts. Does not launch ROS nodes.
EOF
}
install_prefix=""
numerical_prefix=""
controller_only=false
robot_names=()
while (($#)); do
  case "$1" in
    --install|--numerical-prefix)
      (($# >= 2)) && [[ -n "$2" && "$2" != -* ]] || fail "Missing value for $1"
      case "$1" in --install) install_prefix=$2 ;; --numerical-prefix) numerical_prefix=$2 ;; esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    --robot)
      (($# >= 2)) && [[ -n "$2" && "$2" != -* ]] || fail "Missing value for --robot"
      case "$2" in
        spot|go1|vision60|spot-kinova) robot_names+=("$2") ;;
        *) fail "Unsupported robot: $2" ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done
if (("${#robot_names[@]}" == 0)); then robot_names=(spot go1 vision60); fi
for prefix in "$install_prefix" "$numerical_prefix"; do
  [[ "$prefix" == /* && "$prefix" != / ]] || fail "Prefixes must be absolute non-root paths."
done
[[ -r "$install_prefix/setup.bash" ]] || fail "Missing installed setup.bash: $install_prefix"

# Inherited builder prefixes can hide missing ament hooks or runtime libraries.
# Source only the installed setup chain, as the deployed entrypoint will do.
env -i HOME="${HOME:-/tmp}" LANG=C.UTF-8 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -s -- "$install_prefix" "$numerical_prefix" "$controller_only" "${robot_names[@]}" <<'RUNTIME'
set -eo pipefail
fail() { printf 'wolf-runtime: %s\n' "$*" >&2; exit 2; }
install_prefix=$(realpath "$1")
numerical_prefix=$(realpath -m "$2")
controller_only=$3
shift 3
robot_names=("$@")
source "$install_prefix/setup.bash"
set -u
[[ "${ROS_VERSION:-}" == 2 && "${ROS_DISTRO:-}" == jazzy ]] || fail "Installed setup must load ROS 2 Jazzy."
command -v ros2 >/dev/null || fail "Installed setup does not expose ros2."

package_prefix() {
  local prefix
  prefix=$(ros2 pkg prefix "$1") || fail "Missing installed package: $1"
  prefix=$(realpath "$prefix")
  [[ "$prefix" == "$install_prefix" || "$prefix" == "$install_prefix/"* ]] ||
    fail "Package $1 was resolved outside the supplied install: $prefix"
  printf '%s\n' "$prefix"
}
require_file() { [[ -s "$1" ]] || fail "Missing installed artifact: $1"; }
is_elf() { [[ $(od -An -tx1 -N4 "$1") == ' 7f 45 4c 46' ]]; }
require_elf() { require_file "$1"; is_elf "$1" || fail "Installed artifact is not ELF: $1"; }
controller_prefix=$(package_prefix wolf_controller)
require_elf "$controller_prefix/lib/libwolf_controller.so"
require_file "$controller_prefix/share/wolf_controller/wolf_controller_plugin.xml"
roots=("$install_prefix")
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT

verify_spot_kinova() {
  local spot_share=$1 kinova_prefix
  kinova_prefix=$(package_prefix kinova_description)
  package_prefix wolf_description_utils >/dev/null
  package_prefix sensors_description >/dev/null
  xacro "$spot_share/robots/spot.urdf.xacro" arm_name:=kinova gazebo:=true floating_base_link:=false \
    > "$temporary/spot-kinova.urdf"
  xacro "$spot_share/robots/spot_kinova.srdf.xacro" > "$temporary/spot-kinova.srdf"

  python3 - "$temporary" "$kinova_prefix/share/kinova_description" <<'PYTHON'
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import unquote

expanded, kinova_share = map(Path, sys.argv[1:])
resource_roots = {Path(root).resolve() for root in os.environ.get("GZ_SIM_RESOURCE_PATH", "").split(os.pathsep)
                  if root}
if kinova_share.resolve().parent not in resource_roots:
    sys.exit("wolf-runtime: installed Kinova share directory is not discoverable by Gazebo")
urdf = ET.parse(expanded / "spot-kinova.urdf").getroot()
srdf = ET.parse(expanded / "spot-kinova.srdf").getroot()
arm_joints = {f"kinova_joint_{index}" for index in range(1, 5)}
actuated = {joint.get("name") for joint in urdf.findall("joint") if joint.get("type") in ("continuous", "revolute")}
systems = urdf.findall("ros2_control")
interfaces = systems[0].findall("joint") if len(systems) == 1 else []
if (len(interfaces) != 16 or {joint.get("name") for joint in interfaces} != actuated
        or not arm_joints <= actuated):
    sys.exit("wolf-runtime: Spot+Kinova requires one control system with 16 named actuator joints")
for joint in interfaces:
    if ([item.get("name") for item in joint.findall("command_interface")] != ["effort"]
            or sorted(item.get("name") for item in joint.findall("state_interface")) != ["effort", "position", "velocity"]):
        sys.exit(f"wolf-runtime: incomplete effort and state interfaces for {joint.get('name')}")
posture = {joint.get("name") for joint in srdf.findall("group_state[@name='standdown']/joint")}
if posture != actuated or urdf.find("link[@name='kinova_end_effector']") is None:
    sys.exit("wolf-runtime: Spot+Kinova model is missing the complete stand-down posture or end-effector frame")

prefix = "package://kinova_description/"
assets = {unquote(mesh.get("filename").removeprefix(prefix)) for mesh in urdf.findall(".//mesh")
          if mesh.get("filename", "").startswith(prefix)}
if not assets:
    sys.exit("wolf-runtime: Spot+Kinova model has no Kinova mesh assets")
for asset in sorted(assets):
    path = (kinova_share / asset).resolve()
    if not path.is_relative_to(kinova_share.resolve()) or not path.is_file() or path.stat().st_size == 0:
        sys.exit(f"wolf-runtime: missing or invalid installed Kinova asset: {asset}")
PYTHON
  printf 'Verified installed Spot+Kinova model with 16 actuator interfaces\n'
}

# Reject images that contain the controller binary but not their advertised
# robot launch adapters. Tactix can narrow this check with --robot vision60.
for robot in "${robot_names[@]}"; do
  description_package="${robot%%-*}_description"
  description_prefix=$(package_prefix "$description_package")
  description_share="$description_prefix/share/$description_package"
  require_file "$description_share/launch/controller.launch.xml"
  if [[ "$robot" == spot-kinova ]]; then
    verify_spot_kinova "$description_share"
  fi
done
if [[ "$controller_only" != true ]]; then
  planner_prefix=$(package_prefix wolf_planner)
  mpc_prefix=$(package_prefix wolf_planner_mpc)
  require_elf "$planner_prefix/lib/wolf_planner/wolf_planner_node"
  for planner_variant in default adaptive; do
    plugin_package="wolf_planner_$planner_variant"
    plugin_prefix=$(package_prefix "$plugin_package")
    require_elf "$plugin_prefix/lib/lib$plugin_package.so"
    require_file "$plugin_prefix/share/$plugin_package/${plugin_package}_plugins.xml"
  done
  [[ -x "$planner_prefix/lib/wolf_planner/wolf_planner_node" ]] || fail "Planner node is not executable."
  for library in libpinocchio.so libhpp-fcl.so; do require_elf "$numerical_prefix/lib/$library"; done
  for header in cppad/cppad.hpp cppad/cg.hpp cppad/cg/cppadcg.hpp; do
    require_file "$mpc_prefix/include/$header"
  done
  roots+=("$numerical_prefix")
  command -v cc >/dev/null || fail "The MPC model generator requires a C compiler."
  command -v g++ >/dev/null || fail "The installed MPC headers require a C++ compiler."
  # WoLF is already compiled. This probe checks the deliberately retained
  # compiler, standard headers and CppAD/CodeGen installation, without a robot.
  printf '#include <cppad/cg.hpp>\nint main() { return 0; }\n' |
    g++ -std=c++17 -I "$mpc_prefix/include" -x c++ -fsyntax-only -
  printf '#include <math.h>\ndouble wolf_probe(double x) { return sin(x); }\n' |
    cc -x c -fPIC -shared -o "$temporary/model.so" - -lm
  ldd "$temporary/model.so"
fi

elf_count=0
find "${roots[@]}" -type f -print0 > "$temporary/installed-files"
while IFS= read -r -d '' artifact; do
  is_elf "$artifact" || continue
  dependencies=$(ldd "$artifact" 2>&1) || { printf '%s\n' "$dependencies" >&2; fail "Cannot load $artifact"; }
  [[ "$dependencies" != *'not found'* ]] || { printf '%s\n' "$dependencies" >&2; fail "Unresolved dependency in $artifact"; }
  elf_count=$((elf_count + 1))
done < "$temporary/installed-files"
((elf_count > 0)) || fail "No installed ELF artifacts were checked."
printf 'Verified %s installed ELF artifacts; controller_only=%s\n' "$elf_count" "$controller_only"
RUNTIME
