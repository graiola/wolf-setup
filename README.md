# WoLF: Whole-body Locomotion Framework for quadruped robots

<p align="center">
  <img src="docs/wolf-logo.jpeg" alt="WoLF logo" width="250" height="185" />
</p>

WoLF brings whole-body control, locomotion planning and robot descriptions into
one framework. This repository provides the installation tools for the work
presented in [A simple yet effective whole-body locomotion framework for quadruped robots](https://hal.archives-ouvertes.fr/hal-03005133/document)
and [WoLF: the Whole-body Locomotion Framework for Quadruped Robots](https://arxiv.org/pdf/2205.06526.pdf).
The original project artwork, demonstrations and publication references are
retained here alongside the current ROS 2 instructions.

| Push recovery | Step reflex | Model predictive locomotion |
| :---: | :---: | :---: |
| <img src="docs/push_recovery.gif" alt="Historical WoLF push-recovery demonstration" width="230" /> | <img src="docs/step_reflex.gif" alt="Historical WoLF step-reflex demonstration" width="230" /> | <img src="docs/mpc.gif" alt="Historical WoLF MPC demonstration" width="230" /> |

*These are research demonstrations from the project's history. They do not
qualify the current ROS 2 deployment, hardware, navigation or arm integration.*

## Start with controller and planner together

The supported setup is **Ubuntu 24.04, ROS 2 Jazzy and Gazebo Harmonic**.
The normal installation includes the controller, default/adaptive MPC planner,
its pinned numerical dependencies, and the Spot, Go1 and Vision60 descriptions:

```bash
git clone https://github.com/graiola/wolf-setup.git
cd wolf-setup
./install.sh --workspace "$HOME/wolf_ws"
source "$HOME/wolf_ws/install/setup.bash"
ros2 launch spot_description controller.launch.xml
```

The existing robot launch starts the controller and planner together. Use
`go1_description` for Go1 or `vision60_description` for Vision60. All three live
in `wolf_descriptions` and use `controller.launch.xml`; the same entrypoints are
available through `./demos/locomotion.sh spot`, `go1` or `vision60`.
Planner autostart means guarded MPC adoption **after an explicit
operator stand-up**; installation and launch do not request stand-up or motion.
`planner_type:=adaptive` selects the adaptive planner.

One normal `install/setup.bash` command loads the ROS underlay, workspace and
planner numerical runtime. The installer does not change shell startup files.
No external OCS2 workspace or ANYbotics terrain workspace is required; retained
numerical source keeps its original licenses and attribution.

### Rebuild or choose a lightweight controller

```bash
./support/build_workspace.sh --workspace "$HOME/wolf_ws" --test
```

The rebuild also selects controller and planner together. Existing build/install
directories are preserved. For an explicitly smaller installation:

```bash
./install.sh --workspace "$HOME/wolf_controller_ws" --controller-only
source "$HOME/wolf_controller_ws/install/setup.bash"
ros2 launch spot_description controller.launch.xml launch_planner:=false
```

Use `--controller-only` on subsequent rebuilds of that workspace as well. This
selects a smaller build; it does not uninstall artifacts from an earlier paired
build. The runtime opt-out `launch_planner:=false` is required when the planner
is absent. The older `--with-planner` and `--fetch-solver-deps` switches remain
accepted for existing automation, but are no longer needed. Contradictory
controller-only, explicit-planner, fetch and offline requests are rejected.

### Source ownership and dependencies

`--install base` installs system/ROS dependencies only. `--install app` reuses
an installed Jazzy environment. The default installs both. A new source checkout
is cloned into `<workspace>/src/wolf`; every child comes from the exact submodule
revision selected by that WoLF checkout. `--branch REF` selects a branch or tag
only when creating the checkout. Existing checkouts are reused unchanged:
there is no automatic pull, reset, deletion or submodule rewrite. Review and
synchronize their pins yourself before rebuilding.
An older paired checkout without the normal numerical environment hook is
rejected with an update instruction; setup never rewrites it to upgrade it.

The planner-owned installer prepares Pinocchio/HPP-FCL under
`<workspace>/numerical`; the solver builds its pinned HPIPM/BLASFEO dependencies.
`--numerical-prefix /absolute/path` selects an already provisioned compatible
prefix. The normal ament environment hook remembers that selected prefix, so a
second manual source command is unnecessary. Prefixes and toolchains are not
arbitrarily relocatable: rebuild after moving them or changing their ABI.

Use `--dry-run` to inspect commands. Unsupported ROS distributions and unsafe
paths are rejected before installation. On another host OS, use the container
instead of mixing Ubuntu packages or unrelated numerical environments.

## Offline and prefetched builds

After preparing the workspace and system dependencies on a connected host:

```bash
./install.sh --workspace "$HOME/wolf_ws" --offline
```

Offline installation reuses the existing pinned WoLF checkout, skips base
package installation and checks the cached rosdep requirements without installing
anything. It does not clone, update rosdep, or permit numerical dependency
fetches. An absent prerequisite is an error, not a reason to access the network.

The default dependency source/build cache is `<workspace>/.cache/wolf`.
`--dependency-cache /absolute/path` selects a different cache. A complete
numerical prefix is reused; otherwise the planner-owned installer builds from
its prefetched sources without `--fetch`. For a new host, transfer the source
checkouts below with their Git metadata and initialized pinned submodules;
leave host-specific build directories behind:

| Cache path | Contents |
| --- | --- |
| `numerical/sources/hpp-fcl` | Pinned HPP-FCL checkout and its `cmake` submodule |
| `numerical/sources/pinocchio` | Pinned Pinocchio checkout and its `cmake` submodule |
| `qp/wolf_blasfeo-src` | Planner-pinned BLASFEO checkout |
| `qp/wolf_hpipm-src` | Planner-pinned HPIPM checkout |

QP caches are checked against the planner's own immutable CMake declarations;
setup does not maintain a second revision list. Installed QP libraries in the
selected prefix can also satisfy the build. Offline CMake uses
`FETCHCONTENT_FULLY_DISCONNECTED=ON`, so missing sources cannot trigger a
download. Reuse binary prefixes only with their matching ROS/compiler/system
ABI. The numerical install receipt records source revisions, patches, CMake
configuration and shared-library closure.

## Containers

```bash
./support/build_docker.sh
./run_docker.sh --gui -- ros2 launch spot_description controller.launch.xml
```

The default local images are `wolf-base:jazzy` and `wolf-app:jazzy`, with
controller and MPC included. `--controller-only` builds the smaller app image;
launch it with `launch_planner:=false`. Builds use Docker Buildx and load the
result locally. `--tag PREFIX` selects another image prefix, and only `--push`
publishes images. No old binary archive is downloaded.

To reuse a prepared source graph, pass `--source /absolute/path/to/wolf`.
It must be a complete standalone clone with its own `.git/` directory and
initialized submodules; an external Git worktree is not a self-contained image
input. Named contexts are mounted read-only and copied inside the image. Host
checkouts and caches are never edited. For an offline app build, first cache the
base image and prepare the source graph/cache, then use:

```bash
./support/build_docker.sh --offline \
  --source /absolute/path/to/wolf \
  --dependency-cache /absolute/path/to/dependency-cache
```

Offline mode builds the app only, requires the local base image and disables
networking in build steps. It copies only dependency source checkouts, not host
build products or numerical libraries. A controller-only offline image does not
need the numerical cache. The container entrypoint sources the same normal
`install/setup.bash` used on the host.

The runner uses host DDS networking and IPC without privileged device access.
`--gui` forwards an existing X11 display and its Xauthority file when provided;
it does not disable display access controls. `--gpu` explicitly requests already
configured NVIDIA container access. `--workspace /absolute/path` mounts a
development directory at `/workspace`. The optional
`support/install_docker.sh` installs Ubuntu's Docker, Buildx and Compose packages;
it does not change host drivers or user group policy.

## Packages and adding a robot

| Repository | Responsibility |
| --- | --- |
| [wolf](https://github.com/graiola/wolf) | Coordinated source revisions |
| [wolf-setup](https://github.com/graiola/wolf-setup) | Installation and build tools |
| [wolf_descriptions](https://github.com/graiola/wolf_descriptions) | Public robot/sensor models and ROS 2 launch integration |
| [wolf_controller](https://github.com/graiola/wolf_controller) | ROS 2 controller plugin and command interfaces |
| [wolf_controller_core](https://github.com/graiola/wolf_controller_core) | Controller lifecycle and locomotion state machine |
| [wolf_controller_utils](https://github.com/graiola/wolf_controller_utils) | Shared controller utilities |
| [wolf_wbid](https://github.com/graiola/wolf_wbid) | Whole-body inverse dynamics |
| [wolf_estimation](https://github.com/graiola/wolf_estimation) | State estimation |
| [wolf_msgs](https://github.com/graiola/wolf_msgs) | ROS 2 messages and services |
| [wolf_planner](https://github.com/graiola/wolf_planner) | Default/adaptive MPC and its numerical implementation |

Start with the description-owned model, contact/joint mappings and controller
configuration when adding a robot. A managed Tactix workspace uses its existing
source manifests and build tools; do not import a second controller/planner graph.
Vision60 follows the same description layout as Spot and Go1 and reuses
`sensors_description`, `wolf_description_utils` and the controller-owned
bringup. Robot geometry, mounts and controller parameters live in its description
package; MPC tuning lives in the `wolf_planner` package's
`config/robots/vision60` directory. There is no
separate Vision60 repository or custom launch/export package to install.
Tactix's Nav2 provider consumes the coordinated WoLF checkout and retains command
authority. Arm payload integration is future work.

## Publications, citation and acknowledgments

The framework's original papers credit Gennaro Raiola, Enrico Mingo Hoffman,
Michele Focchi, Nikos Tsagarakis and Claudio Semini. The bibliographic entries
below are retained from this repository's original README. Please cite the
relevant publications when using WoLF in research:

```bibtex
@article{raiola2020simple,
  title={A simple yet effective whole-body locomotion framework for quadruped robots},
  author={Raiola, Gennaro and Mingo Hoffman, Enrico and Focchi, Michele and Tsagarakis, Nikos and Semini, Claudio},
  journal={Frontiers in Robotics and AI},
  volume={7},
  pages={159},
  year={2020},
  publisher={Frontiers}
}

@article{raiola2022wolf,
  title={WoLF: the Whole-body Locomotion Framework for Quadruped Robots},
  author={Raiola, Gennaro and Focchi, Michele and Hoffman, Enrico Mingo},
  journal={arXiv preprint arXiv:2205.06526},
  year={2022}
}
```

The logo and research animations are the original files from this repository.
`wolf-setup` uses the [MIT license](LICENSE); each component and retained
third-party dependency keeps its own license and attribution. Historical
research demonstrations are preserved without reinstating retired runtime
features. See the [changelog](CHANGELOG.md) for the project's history.

## Packaging and validation

To build a Debian package with already installed build dependencies:

```bash
./support/build_debians.sh --package /absolute/path/to/ros/package \
  --output /absolute/path/to/debs
```

Install bloom/debhelper and the package's dependencies first. Packaging uses a
temporary copy, keeps normal shared-library/dependency checks, and does not
install the output or modify `/opt/ros`. Unregistered source-owned dependencies
need the project's release packaging workflow.

```bash
python3 -m pytest tests
```

Setup tests cover defaults, offline/cache behavior, argument/path handling,
container source selection and preservation of existing work. Native source,
image, simulator and hardware acceptance remain separate gates. The maintained
graph excludes legacy navigation projects, wheeled controllers, Husky and the
old runtime GUI/logger. Current source and native validation boundaries belong
to the controller/planner repositories. The supported simulator pairing follows
[Gazebo's ROS installation documentation](https://gazebosim.org/docs/harmonic/ros_installation/).
