#!/usr/bin/env bash
# Packages are already compiled. Load their installed environment, then exec argv.
set -e
source /opt/wolf_ws/install/setup.bash
exec "$@"
