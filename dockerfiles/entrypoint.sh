#!/usr/bin/env bash
set -e
# The normal colcon environment includes its ROS underlay and the planner's
# numerical runtime hook. Host and container users source the same entrypoint.
source /opt/wolf_ws/install/setup.bash
exec "$@"
