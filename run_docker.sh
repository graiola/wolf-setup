#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/support/common.sh"
usage() { echo "Usage: $0 [--image IMAGE] [--gui] [--gpu] [--workspace PATH] [--dry-run] [-- COMMAND...]"; }
image=wolf-app:jazzy
gui=false
gpu=false
workspace=""
while (($#)); do
  case "$1" in
    --image|--workspace)
      wolf_value "$@"
      if [[ "$1" == --image ]]; then image="$2"; else workspace="$2"; fi
      shift 2 ;;
    --gui) gui=true; shift ;;
    --gpu) gpu=true; shift ;;
    --dry-run) WOLF_DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    *) usage >&2; wolf_die "Unknown option: $1" ;;
  esac
done
arguments=(run --rm --init --network host --ipc host)
[[ ! -t 0 ]] || arguments+=(-it)
if [[ "$gui" == true ]]; then
  [[ -n "${DISPLAY:-}" && -d /tmp/.X11-unix ]] || wolf_die "An X11 display is required for --gui."
  arguments+=(-e DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix:ro)
  if [[ -n "${XAUTHORITY:-}" && -r "$XAUTHORITY" ]]; then
    arguments+=(-e XAUTHORITY=/tmp/wolf.xauth -v "$XAUTHORITY:/tmp/wolf.xauth:ro")
  fi
fi
if [[ "$gpu" == true ]]; then arguments+=(--gpus all); fi
if [[ -n "$workspace" ]]; then
  [[ -d "$workspace" && "$workspace" == /* ]] || wolf_die "Workspace must be an existing absolute directory."
  arguments+=(-v "$workspace:/workspace")
fi
if (($# == 0)); then set -- bash; fi
wolf_run docker "${arguments[@]}" "$image" "$@"
