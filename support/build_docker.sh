#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() { echo "Usage: $0 [--image base|app|all] [--branch REF] [--with-planner] [--fetch-solver-deps] [--tag PREFIX] [--push] [--dry-run]"; }
image=all
revision=master
tag=wolf
with_planner=false
fetch_solver=false
push=false
while (($#)); do
  case "$1" in
    -i|--image|-b|--branch|--tag|-r|--ros|-d|--distro)
      wolf_value "$@"
      case "$1" in
        -i|--image) image="$2" ;; -b|--branch) revision="$2" ;; --tag) tag="$2" ;;
        -r|--ros) wolf_distro "$2" ;; -d|--distro) [[ "$2" == noble ]] || wolf_die "Use noble." ;;
      esac
      shift 2 ;;
    --with-planner) with_planner=true; shift ;;
    --fetch-solver-deps) fetch_solver=true; shift ;;
    --push) push=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
[[ "$image" =~ ^(base|app|all)$ ]] || wolf_die "Image must be base, app or all."
[[ "$fetch_solver" == false || "$with_planner" == true ]] || wolf_die "Dependency fetching requires --with-planner."
if [[ "$image" != app ]]; then
  wolf_run docker build -f "$WOLF_SETUP_ROOT/dockerfiles/base/Dockerfile" -t "$tag-base:jazzy" "$WOLF_SETUP_ROOT"
fi
if [[ "$image" != base ]]; then
  wolf_run docker build -f "$WOLF_SETUP_ROOT/dockerfiles/app/Dockerfile" -t "$tag-app:jazzy" \
    --build-arg "BASE_IMAGE=$tag-base:jazzy" --build-arg "WOLF_REF=$revision" \
    --build-arg "WITH_PLANNER=$with_planner" --build-arg "FETCH_SOLVER_DEPS=$fetch_solver" "$WOLF_SETUP_ROOT"
fi
if [[ "$push" == true ]]; then
  if [[ "$image" != app ]]; then wolf_run docker push "$tag-base:jazzy"; fi
  if [[ "$image" != base ]]; then wolf_run docker push "$tag-app:jazzy"; fi
fi
