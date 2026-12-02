#!/usr/bin/env bash
set -e
source /opt/ros/jazzy/setup.bash
if [[ -r /opt/wolf_ws/numerical/setup.bash ]]; then
  source /opt/wolf_ws/numerical/setup.bash
fi
source /opt/wolf_ws/install/setup.bash
exec "$@"
