# Setup configuration

`jazzy/` is the supported Ubuntu 24.04 / ROS 2 Jazzy / Gazebo Harmonic lane.

- `sys_deps_list.txt`: exact Ubuntu apt package names.
- `ros_deps_list.txt`: ROS package suffixes, prefixed with `ros-jazzy-`.
- `wolf_list.txt`: standalone controller/description build roots.
- `planner_list.txt`: the planner build root, selected by default alongside the controller.

Lists allow comments and blank lines. Colcon discovers transitive source
packages and orders them; these lists are not manual dependency-order ledgers.
Rosdep operates on the selected build closure, not every unrelated package in
a developer workspace. Source-owned numerical libraries are installed through
`wolf_planner_mpc/tools/install_numerical_dependencies.sh` and its documented
prefix rather than a second middleware workspace.

The coordinated source graph belongs to `wolf/.gitmodules`; Tactix-managed
builds use their own manifests. Setup has no competing source manifest, custom
rosdep server or binary archive downloader.
