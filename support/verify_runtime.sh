#!/usr/bin/env bash
# Verify the installed image closure without launching a controller or planner.
# This standalone helper is shared with Tactix's final Nav2 image build stage.
set -euo pipefail
fail() { printf 'wolf-runtime: %s\n' "$*" >&2; exit 2; }
usage() {
  cat <<EOF
Usage: $0 --install PATH --numerical-prefix PATH [--controller-only]
Check installed ROS 2 artifacts and ELF dependencies in a fresh environment.
Paired builds also check numerical libraries and compile model-codegen headers.
Accepts both merged and isolated colcon install layouts. Does not launch ROS nodes.
EOF
}
install_prefix=""
numerical_prefix=""
controller_only=false
while (($#)); do
  case "$1" in
    --install|--numerical-prefix)
      (($# >= 2)) && [[ -n "$2" && "$2" != -* ]] || fail "Missing value for $1"
      case "$1" in --install) install_prefix=$2 ;; --numerical-prefix) numerical_prefix=$2 ;; esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done
for prefix in "$install_prefix" "$numerical_prefix"; do
  [[ "$prefix" == /* && "$prefix" != / ]] || fail "Prefixes must be absolute non-root paths."
done
[[ -r "$install_prefix/setup.bash" ]] || fail "Missing installed setup.bash: $install_prefix"

# Inherited builder prefixes can hide missing ament hooks or runtime libraries.
# Source only the installed setup chain, as the deployed entrypoint will do.
env -i HOME="${HOME:-/tmp}" LANG=C.UTF-8 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -s -- "$install_prefix" "$numerical_prefix" "$controller_only" <<'RUNTIME'
set -eo pipefail
fail() { printf 'wolf-runtime: %s\n' "$*" >&2; exit 2; }
install_prefix=$(realpath "$1")
numerical_prefix=$(realpath -m "$2")
controller_only=$3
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
if [[ "$controller_only" != true ]]; then
  planner_prefix=$(package_prefix wolf_planner)
  mpc_prefix=$(package_prefix wolf_planner_mpc)
  require_elf "$planner_prefix/lib/wolf_planner/wolf_planner_node"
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
