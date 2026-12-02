#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  echo "Install Ubuntu 24.04 docker.io, docker-buildx and docker-compose-v2 packages."; exit 0
fi
(($# == 0)) || wolf_die "Unknown option: $1"
wolf_platform
wolf_root apt-get update
wolf_root apt-get install -y docker.io docker-buildx docker-compose-v2
echo "Docker is installed. Configure user access using your host policy."
