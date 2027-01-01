"""Exercise the shared image verifier with native ELF/loader/compiler fixtures.

These are installed-layout regression tests, not Docker-image qualification.
ROS package discovery is a fixture; shared libraries and compiler probes are real.
"""

import os
from pathlib import Path
import shlex
import shutil
import subprocess
import xml.etree.ElementTree as ET

import pytest

ROOT = Path(__file__).resolve().parents[1]


def compile_shared(output, code, *arguments):
    compiler = shutil.which("cc")
    if not compiler:
        pytest.skip("A C compiler is required for native installed-loader fixtures")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([compiler, "-x", "c", "-fPIC", "-shared", "-o", str(output), "-", *arguments],
                   input=code, text=True, capture_output=True, check=True, timeout=30)


def runtime_layout(root, *, merged=True, paired=True, numerical_hook=True):
    install = root / "installed workspace"
    numerics = root / "numerics"
    install.mkdir(parents=True)
    package_names = ("wolf_controller", "spot_description", "go1_description",
                     "vision60_description")
    if paired:
        package_names += ("wolf_planner", "wolf_planner_mpc",
                          "wolf_planner_default", "wolf_planner_adaptive")
    prefixes = {name: install if merged else install / name for name in package_names}
    controller = prefixes["wolf_controller"] / "lib/libwolf_controller.so"
    if paired:
        compile_shared(numerics / "lib/libfixture.so", "double dependency(void) { return 1.; }")
        compile_shared(controller, "extern double dependency(void); double controller(void) { return dependency(); }",
                       "-L" + str(numerics / "lib"), "-lfixture")
        for library in ("libpinocchio.so", "libhpp-fcl.so"):
            compile_shared(numerics / "lib" / library, "double numerical(void) { return 1.; }")
        node = prefixes["wolf_planner"] / "lib/wolf_planner/wolf_planner_node"
        node.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile("/bin/true", node)
        node.chmod(0o755)
        for header in ("cppad/cppad.hpp", "cppad/cg.hpp", "cppad/cg/cppadcg.hpp"):
            path = prefixes["wolf_planner_mpc"] / "include" / header
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("// Fixture model-codegen header; real headers are checked in image builds.\n")
        for plugin_name in ("wolf_planner_default", "wolf_planner_adaptive"):
            compile_shared(prefixes[plugin_name] / "lib" / f"lib{plugin_name}.so",
                           "int planner_plugin(void) { return 1; }")
            xml = prefixes[plugin_name] / f"share/{plugin_name}/{plugin_name}_plugins.xml"
            xml.parent.mkdir(parents=True, exist_ok=True)
            xml.write_text(f'<library path="{plugin_name}"/>\n')
    else:
        compile_shared(controller, "double controller(void) { return 1.; }")
    plugin = prefixes["wolf_controller"] / "share/wolf_controller/wolf_controller_plugin.xml"
    plugin.parent.mkdir(parents=True, exist_ok=True)
    plugin.write_text('<library path="wolf_controller"/>\n')
    for robot in ("spot", "go1", "vision60"):
        package = f"{robot}_description"
        launch = prefixes[package] / f"share/{package}/launch/controller.launch.xml"
        launch.parent.mkdir(parents=True, exist_ok=True)
        launch.write_text("<launch/>\n")
    bin_dir = root / "fixture-bin"
    bin_dir.mkdir()
    ros2 = bin_dir / "ros2"
    ros2.write_text("#!/bin/bash\nset -eu\n[[ $1 == pkg && $2 == prefix ]] || exit 99\ncase $3 in\n" +
                    "".join(f"{name}) printf '%s\\n' {shlex.quote(str(prefix))} ;;\n" for name, prefix in prefixes.items()) +
                    "*) exit 1 ;;\nesac\n")
    ros2.chmod(0o755)
    setup = "export ROS_VERSION=2 ROS_DISTRO=jazzy\n" + f"export PATH={shlex.quote(str(bin_dir))}:$PATH\n"
    if numerical_hook:
        setup += f"export LD_LIBRARY_PATH={shlex.quote(str(numerics / 'lib'))}\n"
    (install / "setup.bash").write_text(setup)
    return install, numerics, prefixes, bin_dir


def verify(install, numerics, *arguments, env=None):
    return subprocess.run(["bash", str(ROOT / "support/verify_runtime.sh"), "--install", str(install),
                           "--numerical-prefix", str(numerics), *arguments],
                          capture_output=True, text=True, timeout=30, env=env)


@pytest.mark.parametrize("merged", [True, False])
def test_fresh_installed_paired_runtime_closes_with_native_libraries(tmp_path, merged):
    install, numerics, _, _ = runtime_layout(tmp_path, merged=merged)
    result = verify(install, numerics, env={**os.environ, "ROS_VERSION": "1", "ROS_DISTRO": "noetic",
                                         "LD_LIBRARY_PATH": "/unrelated/builder/libraries"})
    assert result.returncode == 0, result.stderr
    assert "Verified 7 installed ELF artifacts; controller_only=false" in result.stdout


def test_controller_only_runtime_does_not_require_numerics_or_planner(tmp_path):
    install, numerics, _, _ = runtime_layout(tmp_path, paired=False)
    result = verify(install, numerics, "--controller-only")
    assert result.returncode == 0, result.stderr
    assert "Verified 1 installed ELF artifacts; controller_only=true" in result.stdout


@pytest.mark.parametrize("problem", ["missing_setup", "missing_planner",
                                    "missing_planner_default", "missing_planner_adaptive",
                                    "missing_planner_default_xml", "missing_planner_adaptive_xml",
                                    "missing_vision60_launch", "missing_go1_launch",
                                    "missing_header", "missing_library",
                                    "non_elf_controller", "non_executable_planner", "broken_compiler"])
def test_incomplete_installed_runtime_is_rejected(tmp_path, problem):
    install, numerics, prefixes, bin_dir = runtime_layout(tmp_path)
    node = prefixes["wolf_planner"] / "lib/wolf_planner/wolf_planner_node"
    if problem == "missing_setup":
        (install / "setup.bash").unlink()
    elif problem == "missing_planner":
        node.unlink()
    elif problem.startswith("missing_planner_"):
        plugin = "wolf_" + problem.removeprefix("missing_").removesuffix("_xml")
        artifact = (f"share/{plugin}/{plugin}_plugins.xml" if problem.endswith("_xml") else f"lib/lib{plugin}.so")
        (prefixes[plugin] / artifact).unlink()
    elif problem in ("missing_vision60_launch", "missing_go1_launch"):
        robot = problem[len("missing_"):-len("_launch")]
        package = f"{robot}_description"
        (prefixes[package] / f"share/{package}/launch/controller.launch.xml").unlink()
    elif problem == "missing_header":
        (prefixes["wolf_planner_mpc"] / "include/cppad/cg.hpp").unlink()
    elif problem == "missing_library":
        (numerics / "lib/libfixture.so").unlink()
    elif problem == "non_elf_controller":
        (prefixes["wolf_controller"] / "lib/libwolf_controller.so").write_text("source is not a compiled plugin\n")
    elif problem == "non_executable_planner":
        node.chmod(0o644)
    else:
        compiler = bin_dir / "g++"
        compiler.write_text("#!/bin/sh\necho 'unusable compiler' >&2\nexit 1\n")
        compiler.chmod(0o755)
    result = verify(install, numerics)
    assert result.returncode != 0
    assert "Verified" not in result.stdout
    if problem == "missing_library":
        assert "libfixture.so => not found" in result.stderr


def test_inherited_library_path_cannot_hide_a_missing_numerical_hook(tmp_path):
    install, numerics, _, _ = runtime_layout(tmp_path, numerical_hook=False)
    result = verify(install, numerics, env={**os.environ, "LD_LIBRARY_PATH": str(numerics / "lib")})
    assert result.returncode != 0
    assert "libfixture.so => not found" in result.stderr


def test_underlay_package_cannot_replace_the_installed_controller(tmp_path):
    install, numerics, _, bin_dir = runtime_layout(tmp_path, paired=False)
    foreign = tmp_path / "foreign-install"
    foreign.mkdir()
    (bin_dir / "ros2").write_text("#!/bin/sh\nprintf '%s\\n' " + shlex.quote(str(foreign)) + "\n")
    result = verify(install, numerics, "--controller-only")
    assert result.returncode != 0
    assert "outside the supplied install" in result.stderr and "Verified" not in result.stdout


def test_failed_artifact_discovery_never_passes_partial_closure(tmp_path):
    install, numerics, prefixes, bin_dir = runtime_layout(tmp_path, paired=False)
    find = bin_dir / "find"
    find.write_text("#!/bin/sh\nprintf '%s\\0' " + shlex.quote(str(prefixes["wolf_controller"] / "lib/libwolf_controller.so")) +
                    "\necho 'unreadable directory' >&2\nexit 1\n")
    find.chmod(0o755)
    result = verify(install, numerics, "--controller-only")
    assert result.returncode != 0
    assert "unreadable directory" in result.stderr and "Verified" not in result.stdout


def test_selected_robot_checks_only_its_declared_launch(tmp_path):
    install, numerics, prefixes, _ = runtime_layout(tmp_path, paired=False)
    (prefixes["spot_description"] / "share/spot_description/launch/controller.launch.xml").unlink()
    subset = verify(install, numerics, "--controller-only", "--robot", "vision60")
    assert subset.returncode == 0, subset.stderr
    all_robots = verify(install, numerics, "--controller-only")
    assert all_robots.returncode != 0
    assert "spot_description" in all_robots.stderr


@pytest.mark.parametrize("arguments, expected", [
    (("--robot", "husky"), "Unsupported robot: husky"),
    (("--robot",), "Missing value for --robot"),
])
def test_robot_selection_rejects_unsupported_or_missing_arguments(tmp_path, arguments, expected):
    install, numerics, _, _ = runtime_layout(tmp_path, paired=False)
    result = verify(install, numerics, "--controller-only", *arguments)
    assert result.returncode == 2
    assert expected in result.stderr
    assert "Verified" not in result.stdout


def test_missing_description_registration_is_not_masked_by_other_packages(tmp_path):
    install, numerics, _, bin_dir = runtime_layout(tmp_path, paired=False)
    ros2 = bin_dir / "ros2"
    ros2.write_text(ros2.read_text().replace("vision60_description)", "retired_vision60)"))
    result = verify(install, numerics, "--controller-only", "--robot", "vision60")
    assert result.returncode != 0
    assert "Missing installed package: vision60_description" in result.stderr


def test_underlay_planner_plugin_cannot_replace_the_selected_build(tmp_path):
    install, numerics, prefixes, bin_dir = runtime_layout(tmp_path, merged=False)
    foreign = tmp_path / "foreign-plugin"
    foreign.mkdir()
    ros2 = bin_dir / "ros2"
    installed = shlex.quote(str(prefixes["wolf_planner_default"]))
    ros2.write_text(ros2.read_text().replace(installed, shlex.quote(str(foreign))))
    result = verify(install, numerics)
    assert result.returncode != 0
    assert "outside the supplied install" in result.stderr
    assert "wolf_planner_default" in result.stderr


@pytest.mark.parametrize("defect", [None, "missing_arm_interface", "missing_mesh", "missing_resource_path"])
def test_opt_in_spot_kinova_verifies_installed_model_closure(tmp_path, defect):
    install, numerics, _, bin_dir = runtime_layout(tmp_path, paired=False)
    ros2 = bin_dir / "ros2"
    cases = "".join(f"{package}) printf '%s\\n' {shlex.quote(str(install))} ;;\n"
                    for package in ("kinova_description", "wolf_description_utils", "sensors_description"))
    ros2.write_text(ros2.read_text().replace("*) exit 1 ;;", cases + "*) exit 1 ;;"))

    share = install / "share"
    robots = share / "spot_description/robots"
    robots.mkdir()
    if defect != "missing_resource_path":
        with (install / "setup.bash").open("a") as setup:
            setup.write(f"export GZ_SIM_RESOURCE_PATH={shlex.quote(str(share))}\n")
    mesh = share / "kinova_description/meshes/link.stl"
    mesh.parent.mkdir(parents=True)
    if defect != "missing_mesh":
        mesh.write_text("mesh fixture\n")

    joints = [f"leg_joint_{index}" for index in range(12)]
    joints += [f"kinova_joint_{index}" for index in range(1, 5)]
    robot = ET.Element("robot", name="spot")
    tip = ET.SubElement(robot, "link", name="kinova_end_effector")
    geometry = ET.SubElement(ET.SubElement(tip, "visual"), "geometry")
    ET.SubElement(geometry, "mesh", filename="package://kinova_description/meshes/link.stl")
    control = ET.SubElement(robot, "ros2_control")
    semantic = ET.Element("robot", name="spot")
    rest = ET.SubElement(semantic, "group_state", name="standdown")
    for name in joints:
        ET.SubElement(robot, "joint", name=name, type="revolute")
        ET.SubElement(rest, "joint", name=name, value="0")
        if defect == "missing_arm_interface" and name == "kinova_joint_4":
            continue
        joint = ET.SubElement(control, "joint", name=name)
        ET.SubElement(joint, "command_interface", name="effort")
        for state in ("effort", "position", "velocity"):
            ET.SubElement(joint, "state_interface", name=state)

    ET.ElementTree(robot).write(robots / "spot.urdf.xacro")
    ET.ElementTree(semantic).write(robots / "spot_kinova.srdf.xacro")
    xacro = bin_dir / "xacro"
    xacro.write_text('#!/bin/sh\nset -eu\ncat "$1"\n')
    xacro.chmod(0o755)
    result = verify(install, numerics, "--controller-only", "--robot", "spot-kinova")
    if defect == "missing_arm_interface":
        assert result.returncode != 0
        assert "16 named actuator joints" in result.stderr
    elif defect == "missing_mesh":
        assert result.returncode != 0
        assert "missing or invalid installed Kinova asset" in result.stderr
    elif defect == "missing_resource_path":
        assert result.returncode != 0
        assert "not discoverable by Gazebo" in result.stderr
    else:
        assert result.returncode == 0, result.stderr
        assert "Verified installed Spot+Kinova model with 16 actuator interfaces" in result.stdout
