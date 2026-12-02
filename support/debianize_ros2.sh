#!/usr/bin/env bash
# Package one ROS 2 package in a temporary copy; never overwrite an installed ROS tree.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() { echo "Usage: $0 --package PATH --output DIRECTORY [--dry-run]"; }
package=""
output=""
while (($#)); do
  case "$1" in
    --package|--output)
      wolf_value "$@"
      if [[ "$1" == --package ]]; then package="$2"; else output="$2"; fi
      shift 2 ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
[[ -f "$package/package.xml" ]] || wolf_die "--package must point to an existing ROS package."
[[ "$output" == /* && "$output" != / ]] || wolf_die "--output must be an absolute non-root path."
wolf_platform
if [[ "$WOLF_DRY_RUN" == true ]]; then
  echo "Copy $package into a temporary directory, run bloom-generate rosdebian and dpkg-buildpackage, save .deb files to $output."
  exit 0
fi
wolf_source_ros
for command in bloom-generate dpkg-buildpackage; do command -v "$command" >/dev/null || wolf_die "Install $command first."; done
temporary="$(mktemp -d)"
trap 'rm -rf -- "$temporary"' EXIT
cp -a -- "$package" "$temporary/package"
cd -- "$temporary/package"
[[ ! -e debian ]] || wolf_die "Source already contains debian/; package it with its own packaging workflow."
bloom-generate rosdebian --os-name ubuntu --os-version noble --ros-distro jazzy
# Dependency failures are errors; do not suppress shared-library or package checks.
dpkg-buildpackage -us -uc -b
mkdir -p -- "$output"
shopt -s nullglob
packages=("$temporary/"*.deb)
((${#packages[@]})) || wolf_die "Packaging produced no .deb files."
cp -- "${packages[@]}" "$output/"
