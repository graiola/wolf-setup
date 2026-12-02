# WoLF setup — ROS 2 Jazzy

Install and build the coordinated WoLF locomotion/controller/planner stack on
**Ubuntu 24.04, ROS 2 Jazzy and Gazebo Harmonic**. This is the single supported
setup tuple. The installer uses ament/colcon, the standard `gz_ros2_control`
backend, and package-owned robot descriptions. It never launches a robot or
changes its control mode.

## Build from source

```bash
git clone https://github.com/graiola/wolf-setup.git
cd wolf-setup
./install.sh --install all --workspace "$HOME/wolf_ws"
source "$HOME/wolf_ws/install/setup.bash"
ros2 launch spot_description controller.launch.xml
```

`--install base` installs system/ROS dependencies only. `--install app` reuses
an installed Jazzy environment, clones `graiola/wolf` into `<workspace>/src/wolf`
and builds the controller, Spot and Go1 targets. All child repositories come
from the exact submodule commits in that WoLF revision. `--branch REF` selects
a branch or release tag only when creating a checkout. Existing checkouts are
reused unchanged; the installer does not pull, reset, delete or rewrite work.
Review/synchronize submodule pins yourself before rebuilding an existing tree.
The installer does not modify shell startup files.

Use `--dry-run` to inspect commands before a machine install. It still validates
options; unsupported distro names are rejected. On another host OS, build the
provided container rather than mixing Ubuntu and ROS packages.

## Build the MPC planner

The complete default/adaptive MPC build is explicit:

```bash
./install.sh --install all --workspace "$HOME/wolf_ws" \
  --with-planner --fetch-solver-deps
source "$HOME/wolf_ws/numerical/setup.bash"
source "$HOME/wolf_ws/install/setup.bash"
./support/build_workspace.sh --workspace "$HOME/wolf_ws" \
  --with-planner --numerical-prefix "$HOME/wolf_ws/numerical" --test
```

`--fetch-solver-deps` allows the solver-owned installer to build its pinned
Pinocchio/HPP-FCL tuple under `<workspace>/numerical`, and allows CMake to fetch
pinned HPIPM/BLASFEO. `--numerical-prefix PATH` selects another user-owned prefix.
System Eigen, Boost and URDFDOM are shared with the rest of the Jazzy build;
do not mix binary environments or source an unrelated numerical overlay.
Source the numerical prefix's `setup.bash` before the workspace in each runtime
shell, so its shared libraries are found. The container entrypoint does this
automatically. The installer records source revisions, CMake configuration and
the resolved shared-library closure under the numerical prefix.
For offline builds, provision the documented tuple and QP dependencies first,
then omit `--fetch-solver-deps`. `build_workspace.sh` uses colcon dependency
selection and preserves existing build/install directories. `--test` runs the
selected package tests and reports failures.

The planner's packages contain the numerical implementation and original
license/provenance notices. No external OCS2 workspace or ANYbotics terrain
workspace is installed. `pinocchio` and `hpp-fcl` rosdep keys are handled by
the explicit coherent numerical prefix for MPC builds; other selected package
dependencies are resolved normally. Consult `wolf_planner/docs` for the tested
solver ABI and numerical acceptance record.

For an already managed Tactix workspace, use its existing source manifests and
build tooling. Do not import a second controller/planner source graph. The
private `vision60_description` owns its model, candidate MPC configuration and
`planner.launch.py`; Tactix's existing Nav2 provider retains command authority.
The public standalone WoLF checkout does not download the private Vision60
repository. Add it through your authorized managed workspace.

## Containers

```bash
./support/build_docker.sh
./run_docker.sh -- bash
./run_docker.sh --gui -- ros2 launch go1_description controller.launch.xml
```

The local images are `wolf-base:jazzy` and `wolf-app:jazzy`. `--with-planner
--fetch-solver-deps` enables the full planner build in the app image. A custom
registry prefix is selected with `--tag`, and images are pushed only with
`--push`. The build context contains this checkout, while `--branch REF`
selects the coordinated WoLF source revision. No unqualified old binary archive
is downloaded.

The runner uses host DDS networking and IPC without privileged device access.
`--gui` forwards an existing X11 display and, when provided, its Xauthority
file; it never disables display access controls. `--gpu` explicitly requests
NVIDIA container access, which must already be configured on the host.
`--workspace /absolute/path` mounts a development directory at `/workspace`.
The optional `support/install_docker.sh` installs Ubuntu's Docker packages;
it does not change host drivers or user group policy.

## Debian packaging

A package can be built with installed build dependencies using bloom:

```bash
./support/build_debians.sh --package /absolute/path/to/ros/package \
  --output /absolute/path/to/debs
```

Install `python3-bloom`, `debhelper` and the package's build dependencies first.
Packaging uses a temporary copy and preserves normal dependency/shared-library
checks. It neither erases a workspace nor overwrites `/opt/ros`. Output packages
are not automatically installed. Packages whose source-owned dependency set
is not registered in rosdep need the project's release packaging workflow.

## Validation and support boundary

```bash
python3 -m pytest tests
```

The local tests cover command selection, rejected arguments, path quoting,
ROS-only package selection and non-destructive dry runs. A source build, an
installed container build and live Gazebo/Isaac acceptance are separate gates;
passing helper tests does not establish robot motion or real-time performance.
Spot/Go1 use a package-owned flat world, or an explicit `world_file` override.
Kinova geometry is retained in the descriptions; Tactix arm payload integration
is future work. Legacy navigation projects, wheeled controllers, Husky and the
old logger/runtime GUI are outside this source graph.

WoLF publications: [framework paper](https://arxiv.org/abs/2205.06526) and
[locomotion paper](https://hal.archives-ouvertes.fr/hal-03005133/document).
The supported ROS/Gazebo pairing follows the
[official Gazebo installation matrix](https://gazebosim.org/docs/harmonic/ros_installation/).
