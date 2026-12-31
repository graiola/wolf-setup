# WoLF: Whole-body Locomotion Framework for quadruped robots

<p align="center">
  <img src="docs/wolf-logo.jpeg" alt="WoLF logo" width="250" height="185" />
</p>

WoLF brings whole-body control, locomotion planning and robot descriptions into
one framework. This repository provides the installation tools for the work
presented in [A simple yet effective whole-body locomotion framework for quadruped robots](https://hal.archives-ouvertes.fr/hal-03005133/document)
and [WoLF: the Whole-body Locomotion Framework for Quadruped Robots](https://arxiv.org/pdf/2205.06526.pdf).
The research demonstrations below illustrate the published framework; the
current distribution and operating limits are documented separately.

| Push recovery | Step reflex | Model predictive locomotion |
| :---: | :---: | :---: |
| <img src="docs/push_recovery.gif" alt="WoLF research push-recovery demonstration" width="230" /> | <img src="docs/step_reflex.gif" alt="WoLF research step-reflex demonstration" width="230" /> | <img src="docs/mpc.gif" alt="WoLF research MPC demonstration" width="230" /> |

*Research demonstrations are not qualification of the current simulation image
or any hardware deployment.*

## Run controller and planner together

WoLF is delivered as a **Docker image with compiled ROS 2 code**. The image uses
Ubuntu 24.04, ROS 2 Jazzy and Gazebo Harmonic. The normal image includes the
controller, default/adaptive MPC planner, its pinned numerical dependencies,
and the Spot, Go1 and Vision60 descriptions.

With Docker Engine and Buildx available:

```bash
git clone https://github.com/graiola/wolf-setup.git
cd wolf-setup
./install.sh
./run_docker.sh --gui -- ros2 launch vision60_description controller.launch.xml
```

`install.sh` builds and loads **`wolf-app:jazzy`** locally. It delegates to
`support/build_docker.sh`; it does not install ROS or WoLF packages on the host.
The build compiles public source inside Docker. There is no separate WoLF Debian
package distribution, binary archive download or package compilation at container
startup. These commands do not assume that a prebuilt registry image is already
published. Image builds and robot qualification are separate gates.

The description-owned launch starts controller and planner together. Use
`spot_description` or `go1_description` for the other supported robots. All three
live in `wolf_descriptions` and use `controller.launch.xml`. Planner autostart
means guarded MPC adoption **after an explicit operator stand-up**; image
preparation and launch do not request stand-up or motion.
`planner_type:=adaptive` selects the adaptive planner.

The entrypoint loads `/opt/wolf_ws/install/setup.bash` and executes the command
literally. Starting the image without a command opens Bash; it does not launch a
robot. One normal setup chain loads the ROS underlay, workspace and numerical
runtime. No external OCS2 workspace or ANYbotics terrain workspace is required.

### What the compiled image contains

| Installed location | Contents |
| --- | --- |
| `/opt/wolf_ws/install` | Compiled controller/planner, robot and sensor assets, ROS launch/configuration, installed numerical headers |
| `/opt/wolf_ws/numerical` | Matching Pinocchio/HPP-FCL libraries, headers and numerical build receipts |
| `/usr/share/wolf/source-revisions.json` | Actual WoLF HEAD, recursive gitlink status and a digest of the setup build context |
| `/usr/share/wolf/licenses` | Original component and third-party license notices |

A separate builder stage owns source checkouts, colcon build/log directories and
numerical source/build caches. Those directories are not copied into the runtime
image. Fixed install prefixes preserve ament hooks and library paths; moving a
binary prefix to a different toolchain or location requires a rebuild.

**The planner still generates numerical model derivatives on first use.** The
runtime deliberately retains C/C++ compilers, standard headers and installed
CppAD/CppADCodeGen headers for that operation. WoLF packages are precompiled;
this numerical model generation is distinct from building ROS packages. A new
model or incompatible model cache can require generation again.

The runner removes its container on exit, including its default model cache.
To retain generated models between runs, use the existing workspace mount:

```bash
mkdir -p "$HOME/wolf-runtime"
./run_docker.sh --workspace "$HOME/wolf-runtime" --gui -- \
  env XDG_CACHE_HOME=/workspace/.cache \
  ros2 launch vision60_description controller.launch.xml
```

Keep this runtime cache local to the same runtime machine and ABI. It is separate
from the dependency **source** cache used for offline image builds below.

The final image build runs `support/verify_runtime.sh` in a fresh environment.
It checks the installed controller plugin, Spot/Go1/Vision60 launch adapters,
both default/adaptive planner libraries and their pluginlib XML descriptors,
planner executable, numerical headers,
compiler probes and ELF dependency closure after loading normal setup.
Consumers staging only one robot, such as a Tactix Vision60 provider image,
can pass `--robot vision60` to narrow the description check; the default checks
all three models. Controller-only images do not require any planner packages.
These are installed-layout checks. For an image built with the optional
Spot+Kinova model, run the installed model check from this setup checkout:

```bash
./run_docker.sh --workspace "$PWD" -- bash /workspace/support/verify_runtime.sh \
  --install /opt/wolf_ws/install --numerical-prefix /opt/wolf_ws/numerical --robot spot-kinova
```

This selection expands the installed URDF and SRDF and checks the 16 actuator
interfaces and the referenced Kinova meshes. For a controller-only image, also
pass `--controller-only`. Gazebo activation and manipulation require separate
simulation qualification.

### Build inputs and image publishing

```bash
./install.sh --dry-run
./install.sh --branch master
./install.sh --source /absolute/path/to/wolf --tag registry.example.com/team/wolf
```

`--branch` selects a public branch or tag when cloning the coordinated
[WoLF repository](https://github.com/graiola/wolf); each child is taken from its
recorded gitlink. A moving branch is resolved at build time. For a release, use
`--source` with a **clean standalone clone checked out at a reviewed commit** and
all recursive submodules at their exact pins. An external Git worktree is not a
self-contained image input. Dirty checkouts and unsynchronized submodules are
rejected before Docker starts. Source and dependency contexts are mounted
read-only, copied into the builder, and never rewritten on the host.

The descriptive metadata records the actual built HEAD and gitlinks, not the
requested branch name. Its setup digest covers the copied setup context, so it
also identifies local setup edits. It is not a second source manifest:
`wolf/.gitmodules` and the selected repository's gitlinks remain authoritative.
The ROS base image is pinned by digest in `dockerfiles/base/Dockerfile`; Ubuntu
and ROS apt package versions are resolved when the dependency images are built.
Rebuilding a source commit alone is therefore not a byte-for-byte image guarantee.
Retain and deploy the qualified image by its immutable registry digest.

The build internals are `wolf-runtime:jazzy` (runtime dependencies) and
`wolf-base:jazzy` (extra build/test dependencies and cached rosdep metadata).
The upstream ROS base can itself include development tools; the delivery boundary
is the compiled install prefixes, with no WoLF source/build trees or startup build.
`--image base` builds both dependency targets; `--image app` reuses them to build
the compiled application. The default builds all three in dependency order.
Every build explicitly selects `--builder default`, Docker's context-bound
[`docker` driver](https://docs.docker.com/build/builders/#default-builder), so the
application can resolve the dependency tags in the same daemon's image store.
This does not change the globally selected builder. Isolated container/remote
BuildKit drivers are outside this local image workflow. `--image app` checks that
both dependency images exist before starting the build.
`--tag PREFIX` changes the common image prefix. No build pushes an image unless
`--push` is explicitly supplied. To publish only an already qualified app image,
use the normal `docker tag` and `docker push` commands for your registry, then
pass its digest to `run_docker.sh --image`.

For an explicitly smaller controller build:

```bash
./install.sh --controller-only --tag wolf-controller
./run_docker.sh --image wolf-controller-app:jazzy --gui -- \
  ros2 launch vision60_description controller.launch.xml launch_planner:=false
```

This selects a controller-only application image. The dependency images still
share the normal toolchain. The runtime opt-out `launch_planner:=false` is required
when the planner is absent. Paired builds are the default. The accepted
`--with-planner` and `--fetch-solver-deps` aliases select the same build;
conflicting mode requests are rejected.

## Offline image builds

Prepare **both dependency images**, a clean complete WoLF clone and the numerical
source cache on a connected build machine first. Transfer the images using
`docker save`/`docker load` when changing machines. Keep the matching architecture,
ROS base and dependency versions. The target Docker builder must be able to use
these local images; no registry pull is a substitute for missing offline inputs.

```bash
./install.sh --image base
# After transferring/preparing the exact source graph and dependency cache:
./install.sh --offline \
  --source /absolute/path/to/wolf \
  --dependency-cache /absolute/path/to/dependency-cache
```

Offline mode builds the app only, checks that both local dependency images exist,
and disables networking in build steps. It checks cached rosdep requirements
without apt installation or rosdep updates. Missing prerequisites are errors.
`--offline` rejects `--push`; publish a qualified image separately when connected.
A controller-only offline image does not require the numerical cache.

Transfer dependency **source** checkouts with their Git metadata and initialized
pinned submodules, not host-specific build products:

| Cache path | Contents |
| --- | --- |
| `numerical/sources/hpp-fcl` | Pinned HPP-FCL checkout and its `cmake` submodule |
| `numerical/sources/pinocchio` | Pinned Pinocchio checkout and its `cmake` submodule |
| `qp/wolf_blasfeo-src` | Planner-pinned BLASFEO checkout |
| `qp/wolf_hpipm-src` | Planner-pinned HPIPM checkout |

The source cache can come from the planner owner's numerical installer and a
prior paired build. The image copies only these source directories and compiles
them against its own toolchain. The dependency image does not contain this cache.
QP caches are checked against the planner's own immutable CMake declarations;
setup does not maintain a second revision list. Offline CMake uses
`FETCHCONTENT_FULLY_DISCONNECTED=ON`, and the numerical installer runs without
`--fetch`. The installed numerical receipt records revisions, patches,
configuration and library closure.

## Running and development

The runner uses host DDS networking and IPC without privileged device access.
`--gui` forwards an existing X11 display and its Xauthority file when provided;
it does not disable display access controls. `--gpu` explicitly requests already
configured NVIDIA container access. `--workspace /absolute/path` mounts a
development directory at `/workspace`. Commands after `--` retain their exact
argument boundaries. The optional `support/install_docker.sh` installs Ubuntu's
Docker, Buildx and Compose packages; it does not change drivers or group policy.

The low-level `support/build_workspace.sh` remains the single source compiler
used by the image builder and developer/test containers. It selects the same
controller/planner closure, reuses the planner-owned numerical installer, and
accepts `--test`, `--offline`, `--numerical-prefix` and `--dependency-cache`.
Build and test an already prepared workspace **inside a builder container**;
these helpers are not a host installation or deployment workflow. Tests are
compiled and run when `--test` is selected, while ordinary image builds disable
package test targets. `support/build_planner_ros2.sh` is a compatibility wrapper
around this same build owner.

## Packages and adding a robot

| Repository | Responsibility |
| --- | --- |
| [wolf](https://github.com/graiola/wolf) | Coordinated source revisions |
| [wolf-setup](https://github.com/graiola/wolf-setup) | Compiled Docker image preparation and run tools |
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
authority. Paired locomotion does not implement arm payload control.

## Publications, citation and acknowledgments

The framework's original papers credit Gennaro Raiola, Enrico Mingo Hoffman,
Michele Focchi, Nikos Tsagarakis and Claudio Semini. Cite the relevant publications when using WoLF in research:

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

`wolf-setup` uses the [MIT license](LICENSE); each component and third-party
dependency keeps its own license and attribution. The displayed artwork and
research animations accompany the cited publications.

## Validation

```bash
python3 -m pytest tests
```

Run the suite in a development environment with pytest, CMake and C/C++ compilers
available; the builder dependencies provide the native tools.

Setup tests cover image defaults, offline/cache behavior, literal argument/path
handling, exact source selection, installed-loader success/rejection cases and
preservation of existing work. Native compiler/loader fixtures exercise the
shared verifier without claiming that a Docker image was built. Native source, image, simulator and hardware acceptance are separate gates.
The [WoLF component overview](https://github.com/graiola/wolf) and the
[planner testing reference](https://github.com/graiola/wolf_planner/blob/master/docs/testing.md)
define the component boundaries and executable validation procedures. The supported simulator pairing follows
[Gazebo's ROS installation documentation](https://gazebosim.org/docs/harmonic/ros_installation/).
