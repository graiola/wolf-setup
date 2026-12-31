# Docker build configuration

`jazzy/` is the supported Ubuntu 24.04 / ROS 2 Jazzy / Gazebo Harmonic lane.

- `runtime_sys_deps_list.txt`: Ubuntu runtime libraries, Python dependencies and
  the compiler/headers needed for numerical model code generation.
- `runtime_ros_deps_list.txt`: runtime ROS suffixes, prefixed with `ros-jazzy-`.
- `build_sys_deps_list.txt`: extra tools for the builder stage.
- `build_ros_deps_list.txt`: extra ROS build/test dependencies.
- `wolf_list.txt`: controller/description build roots.
- `planner_list.txt`: planner root, selected alongside the controller by default.

Only Docker dependency stages install these apt packages. Runtime dependencies
are inherited by the builder; the deployed application stage inherits only the
runtime dependency image and copies compiled install prefixes from the builder.
Apt supplies Ubuntu/ROS dependencies, not WoLF binary packages.

Lists allow comments and blank lines. Colcon discovers transitive source
packages and orders them; these lists are not manual dependency-order ledgers.
Rosdep checks the selected build closure before compilation. It never silently
adds builder-only libraries that would be missing from the runtime image.
Source-owned numerical libraries are compiled through
`wolf_planner_mpc/tools/install_numerical_dependencies.sh`, whose configured
prefix is retained in the installed environment hook.

The source graph is selected by the immutable [WoLF meta-repository](https://github.com/graiola/wolf)
and its recursive gitlinks. Tactix-managed builds use their own source lock.
The setup configuration selects build roots and dependencies, not source revisions.
