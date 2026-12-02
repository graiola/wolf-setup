"""Exercise the setup CLI without installing packages or touching developer work."""
from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


def run(script, *arguments):
    return subprocess.run(["bash", str(ROOT / script), *map(str, arguments)],
                          capture_output=True, text=True, timeout=10)


@pytest.mark.parametrize("script", ["install.sh", "run_docker.sh", "support/build_docker.sh",
                                   "support/build_workspace.sh", "support/debianize_ros2.sh"])
def test_help(script):
    result = run(script, "--help")
    assert result.returncode == 0
    assert "Usage:" in result.stdout


@pytest.mark.parametrize("arguments", [["--ros", "noetic"], ["--ros", "humble"],
    ["--ros"], ["--install", "unknown"], ["--workspace", "/"],
    ["--workspace", "relative"], ["--numerical-prefix", "relative"],
    ["--numerical-prefix", "/"], ["--fetch-solver-deps"], ["--unknown"]])
def test_invalid_install_arguments_fail_before_side_effects(arguments):
    result = run("install.sh", "--dry-run", *arguments)
    assert result.returncode == 2
    assert "apt-get" not in result.stdout
    assert "git clone" not in result.stdout


def test_install_dry_run_uses_the_selected_checkout_and_package_closure(tmp_path):
    workspace = tmp_path / "robot workspace"
    result = run("install.sh", "--install", "app", "--workspace", workspace,
                 "--branch", "release/ros2", "--dry-run")
    assert result.returncode == 0, result.stderr
    assert "--branch release/ros2" in result.stdout
    assert "--packages-up-to wolf_controller spot_description go1_description" in result.stdout
    assert "--paths-only" in result.stdout
    assert "robot\\ workspace" in result.stdout
    assert not workspace.exists()


def test_full_planner_build_is_explicit(tmp_path):
    workspace = tmp_path / "ws"
    (workspace / "src").mkdir(parents=True)
    ordinary = run("support/build_workspace.sh", "--workspace", workspace, "--dry-run")
    assert ordinary.returncode == 0
    assert "wolf_planner " not in ordinary.stdout
    planner = run("support/build_workspace.sh", "--workspace", workspace,
                  "--with-planner", "--fetch-solver-deps", "--test", "--dry-run")
    assert planner.returncode == 0
    assert "wolf_planner" in planner.stdout
    assert "-DWOLF_PLANNER_MPC_FETCH_QP_DEPS=ON" in planner.stdout
    assert "colcon test-result --verbose" in planner.stdout
    assert not (workspace / "build").exists()


def test_planner_installs_system_dependencies_before_explicit_source_fetch(tmp_path):
    result = run("install.sh", "--install", "app", "--workspace", tmp_path / "ws",
                 "--with-planner", "--fetch-solver-deps", "--dry-run")
    assert result.returncode == 0, result.stderr
    assert "--skip-keys pinocchio\\ hpp-fcl" in result.stdout
    assert any(line.rstrip().endswith("--fetch") for line in result.stdout.splitlines())
    assert result.stdout.index("rosdep install") < result.stdout.index("install_numerical_dependencies.sh")
    assert "numerical/setup.bash" in result.stdout


def test_existing_checkout_and_unsynchronized_pins_are_preserved(tmp_path):
    source = tmp_path / "ws/src/wolf"
    source.mkdir(parents=True)
    subprocess.run(["git", "init", "-q", str(source)], check=True)
    modules = source / ".gitmodules"
    modules.write_text('[submodule "child"]\n\tpath = child\n\turl = https://example.invalid/child.git\n')
    subprocess.run(["git", "-C", str(source), "add", ".gitmodules"], check=True)
    subprocess.run(["git", "-C", str(source), "-c", "user.name=Setup Test", "-c",
                    "user.email=test@example.invalid", "commit", "-qm", "fixture"], check=True)
    revision = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
    ordinary = run("install.sh", "--install", "app", "--workspace", tmp_path / "ws", "--dry-run")
    assert ordinary.returncode == 0, ordinary.stderr
    assert "Reusing" in ordinary.stdout and "git clone" not in ordinary.stdout
    subprocess.run(["git", "-C", str(source), "update-index", "--add", "--cacheinfo",
                    f"160000,{revision},child"], check=True)
    before = subprocess.check_output(["git", "-C", str(source), "diff", "--cached"], text=True)
    mismatch = run("install.sh", "--install", "app", "--workspace", tmp_path / "ws", "--dry-run")
    assert mismatch.returncode == 2
    assert "Submodule pins are not synchronized" in mismatch.stderr
    assert "rosdep install" not in mismatch.stdout
    assert subprocess.check_output(["git", "-C", str(source), "diff", "--cached"], text=True) == before


def test_container_defaults_and_push_require_explicit_selection():
    result = run("support/build_docker.sh", "--dry-run")
    assert result.returncode == 0
    assert "wolf-base:jazzy" in result.stdout and "wolf-app:jazzy" in result.stdout
    assert "docker push" not in result.stdout
    assert "rm " not in result.stdout
    pushed = run("support/build_docker.sh", "--image", "base", "--tag", "registry/wolf", "--push", "--dry-run")
    assert pushed.returncode == 0
    assert "docker push registry/wolf-base:jazzy" in pushed.stdout
    assert "wolf-app" not in pushed.stdout


def test_runner_passes_literal_command_arguments():
    result = run("run_docker.sh", "--dry-run", "--", "printf", "%s", "spaces and $literal")
    assert result.returncode == 0
    assert "--network host" in result.stdout
    assert "--privileged" not in result.stdout
    assert "spaces\\ and\\ \\$literal" in result.stdout


@pytest.mark.parametrize("script", sorted(ROOT.rglob("*.sh")))
def test_shell_syntax(script):
    result = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
