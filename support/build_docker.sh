#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
usage() {
  cat <<EOF
Usage: $0 [--image base|app|all] [--branch REF] [--controller-only]
          [--source PATH] [--dependency-cache PATH] [--offline]
          [--tag PREFIX] [--push] [--dry-run]
Build controller + MPC by default. Local images are loaded through Docker Buildx.
Uses --builder default (the Docker driver for the current Docker context).
Only PREFIX-app:jazzy is deployed; runtime/base images are build dependencies.
Offline app builds require both local dependency images and a clean --source clone;
paired offline builds also require prefetched --dependency-cache sources.
--with-planner and --fetch-solver-deps are accepted aliases for the default build.
EOF
}
image=all
image_explicit=false
revision=master
tag=wolf
wolf_build_defaults
source_path=""
push=false
while (($#)); do
  case "$1" in
    -i|--image|-b|--branch|--tag|-r|--ros|-d|--distro|--source|--dependency-cache)
      wolf_value "$@"
      case "$1" in
        -i|--image) image="$2"; image_explicit=true ;; -b|--branch) revision="$2" ;; --tag) tag="$2" ;;
        --source) source_path="$2" ;; --dependency-cache) dependency_cache="$2" ;;
        -r|--ros) wolf_distro "$2" ;; -d|--distro) [[ "$2" == noble ]] || wolf_die "Use noble." ;;
      esac
      shift 2 ;;
    --controller-only) controller_only=true; shift ;;
    --offline) offline=true; shift ;;
    --with-planner) explicit_planner=true; shift ;;
    --fetch-solver-deps) explicit_fetch=true; shift ;;
    --push) push=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
[[ "$image" =~ ^(base|app|all)$ ]] || wolf_die "Image must be base, app or all."
wolf_validate_build_options
[[ "$revision" != -* && "$revision" != *[[:space:]]* ]] || wolf_die "Invalid branch/tag name."
[[ "$tag" =~ ^[a-z0-9]([a-z0-9._:/-]*[a-z0-9])?$ && "$tag" != *://* ]] ||
  wolf_die "Tag prefix must be a lowercase Docker repository name without a tag or digest."
[[ "${tag##*/}" != *:* ]] || wolf_die "Tag prefix must not contain a tag."
if [[ -n "$source_path" ]]; then
  wolf_absolute_path "Source checkout" "$source_path"
  wolf_validate_source "$source_path"
fi
if [[ -n "$dependency_cache" ]]; then
  [[ -d "$dependency_cache" ]] || wolf_die "Dependency cache must be an existing directory."
fi
if [[ "$offline" == true ]]; then
  [[ "$image_explicit" == true ]] || image=app
  [[ "$image" == app ]] || wolf_die "Offline mode builds only app; provision its runtime/base images first."
  [[ -n "$source_path" ]] || wolf_die "Offline image builds require --source."
  [[ "$with_planner" == false || -n "$dependency_cache" ]] ||
    wolf_die "Offline paired image builds require prefetched --dependency-cache sources."
  [[ "$push" == false ]] || wolf_die "--offline cannot push images; publish separately from a connected host."
fi
if [[ "$image" == app ]]; then
  wolf_run docker image inspect "$tag-base:jazzy" "$tag-runtime:jazzy" ||
    wolf_die "Both dependency images must exist in the current Docker context; prepare them with --image base."
fi
# Daemon-local dependency tags are unavailable to isolated container/remote
# BuildKit drivers. Select the context-bound Docker driver per command without
# changing the user's globally selected builder or attempting registry fallback.
if [[ "$image" != app ]]; then
  wolf_run docker buildx build --load --builder default --target runtime-base \
    -f "$WOLF_SETUP_ROOT/dockerfiles/base/Dockerfile" -t "$tag-runtime:jazzy" "$WOLF_SETUP_ROOT"
  wolf_run docker buildx build --load --builder default --target build-base \
    -f "$WOLF_SETUP_ROOT/dockerfiles/base/Dockerfile" -t "$tag-base:jazzy" "$WOLF_SETUP_ROOT"
fi
if [[ "$image" != base ]]; then
  build_options=(--load --builder default --pull=false)
  [[ "$offline" == false ]] || build_options+=(--network none)
  # Named local contexts avoid copying into or rewriting the caller's checkout.
  # Unused mounts get this small setup context and are never copied into sources.
  wolf_run docker buildx build "${build_options[@]}" -f "$WOLF_SETUP_ROOT/dockerfiles/app/Dockerfile" -t "$tag-app:jazzy" \
    --build-arg "BASE_IMAGE=$tag-base:jazzy" --build-arg "RUNTIME_IMAGE=$tag-runtime:jazzy" --build-arg "WOLF_REF=$revision" \
    --build-arg "CONTROLLER_ONLY=$controller_only" --build-arg "OFFLINE=$offline" \
    --build-arg "LOCAL_SOURCE=$([[ -n "$source_path" ]] && echo true || echo false)" \
    --build-arg "LOCAL_DEPENDENCY_CACHE=$([[ -n "$dependency_cache" ]] && echo true || echo false)" \
    --build-context "wolf_source=${source_path:-$WOLF_SETUP_ROOT}" \
    --build-context "wolf_dependencies=${dependency_cache:-$WOLF_SETUP_ROOT}" "$WOLF_SETUP_ROOT"
fi
if [[ "$push" == true ]]; then
  if [[ "$image" != app ]]; then
    wolf_run docker push "$tag-runtime:jazzy"
    wolf_run docker push "$tag-base:jazzy"
  fi
  if [[ "$image" != base ]]; then wolf_run docker push "$tag-app:jazzy"; fi
fi
