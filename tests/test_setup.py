"""Exercise setup selection, offline dependencies and source preservation."""
import importlib.util
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[1]


def run(script, *arguments, env=None):
    return subprocess.run(["bash", str(ROOT / script), *map(str, arguments)],
                          capture_output=True, text=True, timeout=20, env=env)


def git(repository, *arguments):
    return subprocess.check_output(["git", "-C", str(repository), *arguments], text=True).strip()


def checkout(path):
    path.mkdir(parents=True)
    subprocess.run(["git", "init", "-q", str(path)], check=True)
    (path / ".gitmodules").write_text("")
    git(path, "add", ".gitmodules")
    git(path, "-c", "user.name=Setup Test", "-c", "user.email=test@example.invalid",
        "commit", "-qm", "fixture")
    return path


def build_command(output):
    return next(shlex.split(line) for line in output.splitlines() if line.startswith("colcon build "))


@pytest.mark.parametrize("script", ["install.sh", "run_docker.sh", "support/build_docker.sh",
                                   "support/build_workspace.sh", "support/build_planner_ros2.sh",
                                   "support/debianize_ros2.sh", "support/install_docker.sh"])
def test_help(script):
    result = run(script, "--help")
    assert result.returncode == 0
    assert "Usage:" in result.stdout or "Install Ubuntu" in result.stdout


@pytest.mark.parametrize("arguments", [["--ros", "noetic"], ["--ros", "humble"],
    ["--ros"], ["--install", "unknown"], ["--workspace", "/"],
    ["--workspace", "relative"], ["--numerical-prefix", "relative"],
    ["--numerical-prefix", "/"], ["--dependency-cache", "relative"],
    ["--offline", "--install", "base"], ["--unknown"]])
def test_invalid_install_arguments_fail_before_side_effects(arguments):
    result = run("install.sh", "--dry-run", *arguments)
    assert result.returncode == 2
    assert "apt-get" not in result.stdout
    assert "git clone" not in result.stdout


@pytest.mark.parametrize("script", ["install.sh", "support/build_workspace.sh", "support/build_docker.sh"])
@pytest.mark.parametrize("arguments", [
    ["--controller-only", "--with-planner"],
    ["--controller-only", "--fetch-solver-deps"],
    ["--offline", "--fetch-solver-deps"],
    ["--controller-only", "--dependency-cache", "/tmp/numerics"],
])
def test_conflicting_build_modes_fail_before_external_actions(script, arguments, tmp_path):
    workspace = tmp_path / "ws"
    (workspace / "src").mkdir(parents=True)
    selection = [] if script.endswith("build_docker.sh") else ["--workspace", workspace]
    result = run(script, *selection, "--dry-run", *arguments)
    assert result.returncode == 2
    assert not any(command in result.stdout for command in ("apt-get", "git clone", "docker build", "colcon build"))


def test_default_install_selects_paired_closure_and_preserves_quoted_paths(tmp_path):
    workspace = tmp_path / "robot workspace $literal"
    result = run("install.sh", "--install", "app", "--workspace", workspace,
                 "--branch", "release/ros2", "--dry-run")
    assert result.returncode == 0, result.stderr
    commands = [shlex.split(line) for line in result.stdout.splitlines()]
    clone = next(command for command in commands if command[:2] == ["git", "clone"])
    assert clone[-1] == str(workspace / "src/wolf")
    assert clone[clone.index("--branch") + 1] == "release/ros2"
    selection = next(command for command in commands if command[:2] == ["colcon", "list"])
    assert selection[selection.index("--packages-up-to") + 1:-1] == [
        "wolf_controller", "spot_description", "go1_description", "vision60_description", "wolf_planner"]
    rosdep = next(command for command in commands if command[:2] == ["rosdep", "install"])
    assert rosdep[-2:] == ["--skip-keys", "pinocchio hpp-fcl"]
    assert result.stdout.index("rosdep install") < result.stdout.index("support/build_workspace.sh")
    assert "numerical/setup.bash" not in result.stdout
    assert not workspace.exists()


def test_default_build_prepares_numerics_and_selects_planner(tmp_path):
    workspace = tmp_path / "robot workspace"
    (workspace / "src").mkdir(parents=True)
    result = run("support/build_workspace.sh", "--workspace", workspace, "--test", "--dry-run")
    assert result.returncode == 0, result.stderr
    command = build_command(result.stdout)
    assert "wolf_planner" in command
    assert "vision60_description" in command
    assert "-DWOLF_PLANNER_MPC_FETCH_QP_DEPS=ON" in command
    assert "-DFETCHCONTENT_FULLY_DISCONNECTED=OFF" in command
    assert f"-DWOLF_PLANNER_MPC_NUMERICAL_PREFIX={workspace}/numerical" in command
    assert f"-DFETCHCONTENT_BASE_DIR={workspace}/.cache/wolf/qp" in command
    installer = next(shlex.split(line) for line in result.stdout.splitlines()
                     if "install_numerical_dependencies.sh" in line)
    assert installer[-1] == "--fetch"
    assert installer[installer.index("--build-root") + 1] == str(workspace / ".cache/wolf/numerical")
    assert "colcon test-result --verbose" in result.stdout
    assert not (workspace / "build").exists()


@pytest.mark.parametrize("robot", ["spot", "go1", "vision60"])
def test_robot_demo_uses_shared_controller_entrypoint_and_preserves_arguments(robot, tmp_path):
    ros2 = tmp_path / "ros2"
    ros2.write_text("#!/usr/bin/env python3\nimport json, sys\nprint(json.dumps(sys.argv[1:]))\n")
    ros2.chmod(0o755)
    arguments = ["robot_name:=robot", "planner_params_file:=/tmp/config with spaces.yaml",
                 "planner_autostart:=false"]
    result = run("demos/locomotion.sh", robot, *arguments,
                 env={**os.environ, "PATH": str(tmp_path) + os.pathsep + os.environ["PATH"]})
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout) == ["launch", f"{robot}_description", "controller.launch.xml", *arguments]


def test_robot_demo_rejects_retired_husky_before_launch(tmp_path):
    ros2 = tmp_path / "ros2"
    ros2.write_text("#!/bin/sh\necho unexpected-launch\n")
    ros2.chmod(0o755)
    result = run("demos/locomotion.sh", "husky",
                 env={**os.environ, "PATH": str(tmp_path) + os.pathsep + os.environ["PATH"]})
    assert result.returncode == 2
    assert result.stdout == ""


def test_controller_only_build_omits_numerical_and_planner_work(tmp_path):
    (tmp_path / "src").mkdir()
    result = run("support/build_workspace.sh", "--workspace", tmp_path,
                 "--controller-only", "--dry-run")
    assert result.returncode == 0, result.stderr
    assert "wolf_planner" not in build_command(result.stdout)
    assert "install_numerical_dependencies" not in result.stdout
    assert "check_qp_cache" not in result.stdout
    assert "NUMERICAL_PREFIX" not in result.stdout


def test_legacy_explicit_flags_and_wrapper_keep_the_same_default_build(tmp_path):
    (tmp_path / "src").mkdir()
    ordinary = run("support/build_workspace.sh", "--workspace", tmp_path, "--dry-run")
    explicit = run("support/build_workspace.sh", "--workspace", tmp_path, "--dry-run",
                   "--with-planner", "--fetch-solver-deps")
    wrapper = run("support/build_planner_ros2.sh", "--workspace", tmp_path, "--dry-run")
    assert ordinary.returncode == explicit.returncode == wrapper.returncode == 0
    assert ordinary.stdout == explicit.stdout == wrapper.stdout


def test_offline_build_disables_fetch_and_reuses_selected_prefix_cache_paths(tmp_path):
    workspace = tmp_path / "ws"
    (workspace / "src").mkdir(parents=True)
    numerical = tmp_path / "prepared numerics"
    cache = tmp_path / "prefetched source"
    result = run("support/build_workspace.sh", "--workspace", workspace, "--offline",
                 "--numerical-prefix", numerical, "--dependency-cache", cache, "--dry-run")
    assert result.returncode == 0, result.stderr
    command = build_command(result.stdout)
    assert "-DFETCHCONTENT_FULLY_DISCONNECTED=ON" in command
    assert f"-DFETCHCONTENT_BASE_DIR={cache}/qp" in command
    assert f"-DWOLF_PLANNER_MPC_NUMERICAL_PREFIX={numerical}" in command
    installer = next(shlex.split(line) for line in result.stdout.splitlines()
                     if "install_numerical_dependencies.sh" in line)
    assert "--fetch" not in installer
    assert installer[installer.index("--build-root") + 1] == str(cache / "numerical")
    assert not numerical.exists() and not cache.exists()


def test_provisioned_numerical_prefix_is_reused_without_installing_again(tmp_path):
    (tmp_path / "src").mkdir()
    prefix = tmp_path / "numerical"
    (prefix / "lib").mkdir(parents=True)
    for path in ("setup.bash", "lib/libpinocchio.so", "lib/libhpp-fcl.so"):
        (prefix / path).touch()
    result = run("support/build_workspace.sh", "--workspace", tmp_path, "--offline", "--dry-run")
    assert result.returncode == 0, result.stderr
    assert "install_numerical_dependencies.sh" not in result.stdout
    assert "-DFETCHCONTENT_FULLY_DISCONNECTED=ON" in build_command(result.stdout)


def test_offline_install_requires_checkout_and_never_installs_or_fetches(tmp_path):
    workspace = tmp_path / "ws"
    absent = run("install.sh", "--workspace", workspace, "--offline", "--dry-run")
    assert absent.returncode == 2
    assert "existing pinned WoLF checkout" in absent.stderr
    assert not any(command in absent.stdout for command in ("apt-get", "git clone", "rosdep"))
    source = checkout(workspace / "src/wolf")
    revision = git(source, "rev-parse", "HEAD")
    prepared = run("install.sh", "--workspace", workspace, "--offline", "--dry-run")
    assert prepared.returncode == 0, prepared.stderr
    assert "rosdep check" in prepared.stdout and "--offline" in prepared.stdout
    assert not any(command in prepared.stdout for command in ("apt-get", "git clone", "rosdep update", "rosdep install"))
    assert git(source, "rev-parse", "HEAD") == revision


def test_existing_checkout_and_unsynchronized_pins_are_preserved(tmp_path):
    source = checkout(tmp_path / "ws/src/wolf")
    (source / ".gitmodules").write_text('[submodule "child"]\n\tpath = child\n\turl = https://example.invalid/child.git\n')
    git(source, "add", ".gitmodules")
    git(source, "-c", "user.name=Setup Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "submodule")
    revision = git(source, "rev-parse", "HEAD")
    ordinary = run("install.sh", "--install", "app", "--workspace", tmp_path / "ws", "--dry-run")
    assert ordinary.returncode == 0, ordinary.stderr
    assert "Reusing" in ordinary.stdout and "git clone" not in ordinary.stdout
    git(source, "update-index", "--add", "--cacheinfo", f"160000,{revision},child")
    before = git(source, "diff", "--cached")
    mismatch = run("install.sh", "--install", "app", "--workspace", tmp_path / "ws", "--dry-run")
    assert mismatch.returncode == 2
    assert "Submodule pins are not synchronized" in mismatch.stderr
    assert "rosdep install" not in mismatch.stdout
    assert git(source, "diff", "--cached") == before


def test_host_install_accepts_a_normal_git_worktree(tmp_path):
    original = checkout(tmp_path / "original")
    source = tmp_path / "ws/src/wolf"
    source.parent.mkdir(parents=True)
    git(original, "worktree", "add", "--detach", str(source), "HEAD")
    result = run("install.sh", "--workspace", tmp_path / "ws", "--offline", "--dry-run")
    assert result.returncode == 0, result.stderr
    assert "Reusing" in result.stdout


def test_container_defaults_are_paired_local_and_use_named_contexts():
    result = run("support/build_docker.sh", "--dry-run")
    assert result.returncode == 0, result.stderr
    commands = [shlex.split(line) for line in result.stdout.splitlines()]
    assert len(commands) == 2
    assert all(command[:4] == ["docker", "buildx", "build", "--load"] for command in commands)
    app = commands[-1]
    assert "CONTROLLER_ONLY=false" in app and "OFFLINE=false" in app
    assert f"wolf_source={ROOT}" in app and f"wolf_dependencies={ROOT}" in app
    assert "docker push" not in result.stdout
    pushed = run("support/build_docker.sh", "--image", "base", "--tag", "registry/wolf", "--push", "--dry-run")
    assert pushed.returncode == 0
    assert "docker push registry/wolf-base:jazzy" in pushed.stdout
    assert "wolf-app" not in pushed.stdout


def test_container_controller_only_switch_is_explicit():
    result = run("support/build_docker.sh", "--controller-only", "--dry-run")
    assert result.returncode == 0
    assert "CONTROLLER_ONLY=true" in result.stdout


@pytest.mark.parametrize("arguments", [["--offline"], ["--offline", "--image", "base"],
                                        ["--source", "/nonexistent/source"]])
def test_unprepared_offline_or_invalid_image_inputs_fail_before_docker(arguments):
    result = run("support/build_docker.sh", *arguments, "--dry-run")
    assert result.returncode == 2
    assert "docker " not in result.stdout


def test_container_contexts_keep_literal_source_paths_and_do_not_mutate_them(tmp_path):
    source = checkout(tmp_path / "source with spaces $literal")
    cache = tmp_path / "cache with spaces"
    cache.mkdir()
    before = git(source, "rev-parse", "HEAD")
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    record = tmp_path / "docker-arguments.jsonl"
    docker = bin_dir / "docker"
    docker.write_text('#!/usr/bin/env python3\nimport json, os, sys\nwith open(os.environ["WOLF_TEST_DOCKER_RECORD"], "a") as f:\n    f.write(json.dumps(sys.argv[1:]) + "\\n")\n')
    docker.chmod(0o755)
    env = {**os.environ, "PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
           "WOLF_TEST_DOCKER_RECORD": str(record)}
    result = run("support/build_docker.sh", "--offline", "--source", source,
                 "--dependency-cache", cache, env=env)
    assert result.returncode == 0, result.stderr
    commands = [json.loads(line) for line in record.read_text().splitlines()]
    assert commands[0] == ["image", "inspect", "wolf-base:jazzy"]
    app = commands[1]
    assert app[:3] == ["buildx", "build", "--load"]
    assert app[app.index("--network") + 1] == "none"
    assert f"wolf_source={source}" in app and f"wolf_dependencies={cache}" in app
    assert "OFFLINE=true" in app and "LOCAL_SOURCE=true" in app
    assert git(source, "rev-parse", "HEAD") == before
    assert not git(source, "status", "--porcelain") and list(cache.iterdir()) == []


def test_image_source_rejects_external_worktree_without_changing_it(tmp_path):
    original = checkout(tmp_path / "original")
    source = tmp_path / "worktree"
    git(original, "worktree", "add", "--detach", str(source), "HEAD")
    result = run("support/build_docker.sh", "--source", source, "--dry-run")
    assert result.returncode == 2
    assert "standalone WoLF clone" in result.stderr
    assert not git(source, "status", "--porcelain")


def test_runner_passes_literal_command_arguments():
    result = run("run_docker.sh", "--dry-run", "--", "printf", "%s", "spaces and $literal")
    assert result.returncode == 0
    command = shlex.split(result.stdout)
    assert command[-3:] == ["printf", "%s", "spaces and $literal"]
    assert "--network" in command and "--privileged" not in command


@pytest.fixture
def cache_validator():
    spec = importlib.util.spec_from_file_location("check_qp_cache", ROOT / "support/check_qp_cache.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.validate


def qp_declaration(path, revisions):
    path.write_text("\n".join(
        f"FetchContent_Declare({name}\n GIT_REPOSITORY https://example.invalid/{name}.git\n GIT_TAG {revision})"
        for name, revision in revisions.items()))
    return path


def test_prefetched_qp_cache_accepts_exact_clean_pins_and_preserves_sources(tmp_path, cache_validator):
    cache = tmp_path / "cache"
    revisions = {name: git(checkout(cache / f"{name}-src"), "rev-parse", "HEAD")
                 for name in ("wolf_blasfeo", "wolf_hpipm")}
    declaration = qp_declaration(tmp_path / "qp.cmake", revisions)
    cache_validator(declaration, cache)
    for name, revision in revisions.items():
        assert git(cache / f"{name}-src", "rev-parse", "HEAD") == revision
        assert not git(cache / f"{name}-src", "status", "--porcelain")


@pytest.mark.parametrize("problem", ["wrong_revision", "dirty", "not_git", "invalid_pin"])
def test_prefetched_qp_cache_refuses_unreviewed_content(tmp_path, cache_validator, problem):
    cache = tmp_path / "cache"
    source = checkout(cache / "wolf_blasfeo-src")
    revision = git(source, "rev-parse", "HEAD")
    declaration = qp_declaration(tmp_path / "qp.cmake", {"wolf_blasfeo": revision, "wolf_hpipm": "a" * 40})
    if problem == "wrong_revision":
        declaration.write_text(declaration.read_text().replace(revision, "b" * 40))
    elif problem == "dirty":
        (source / "unreviewed.txt").write_text("local work")
    elif problem == "not_git":
        shutil.rmtree(source / ".git")
    else:
        declaration.write_text(declaration.read_text().replace(revision, "main"))
    with pytest.raises(ValueError):
        cache_validator(declaration, cache)
    if problem == "dirty":
        assert (source / "unreviewed.txt").read_text() == "local work"


@pytest.mark.parametrize("prefetched", [False, True])
def test_actual_cmake_offline_arguments_never_fetch_and_reuse_populated_sources(tmp_path, prefetched):
    cmake = os.environ.get("WOLF_TEST_CMAKE") or shutil.which("cmake")
    if not cmake:
        pytest.skip("CMake is required for the native disconnected dependency regression")
    workspace = tmp_path / "ws"
    (workspace / "src").mkdir(parents=True)
    dry_run = run("support/build_workspace.sh", "--workspace", workspace, "--offline", "--dry-run")
    assert dry_run.returncode == 0
    command = build_command(dry_run.stdout)
    cmake_args = command[command.index("--cmake-args") + 1:]
    source = tmp_path / "project"
    source.mkdir()
    declaration = qp_declaration(source / "dependencies.cmake", {"wolf_blasfeo": "a" * 40, "wolf_hpipm": "b" * 40})
    (source / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.16)\nproject(offline_cache NONE)\ninclude(FetchContent)\n'
        f'include("{declaration}")\nFetchContent_MakeAvailable(wolf_blasfeo wolf_hpipm)\n'
        'if(NOT TARGET blasfeo OR NOT TARGET hpipm)\n'
        ' message(FATAL_ERROR "Pinned dependencies are not present in the offline cache")\nendif()\n')
    if prefetched:
        for name, target in (("wolf_blasfeo", "blasfeo"), ("wolf_hpipm", "hpipm")):
            dependency = workspace / f".cache/wolf/qp/{name}-src"
            dependency.mkdir(parents=True)
            (dependency / "CMakeLists.txt").write_text(
                f'add_library({target} INTERFACE)\nfile(WRITE "${{CMAKE_BINARY_DIR}}/{target}-loaded" "yes")\n')
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    git_calls = tmp_path / "unexpected-git-calls"
    fake_git = bin_dir / "git"
    fake_git.write_text('#!/bin/sh\nprintf "git-called\\n" >> "$WOLF_TEST_GIT_RECORD"\nexit 99\n')
    fake_git.chmod(0o755)
    env = {**os.environ, "PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
           "WOLF_TEST_GIT_RECORD": str(git_calls)}
    result = subprocess.run([cmake, "-S", str(source), "-B", str(tmp_path / "build"), *cmake_args],
                            capture_output=True, text=True, timeout=30, env=env)
    assert not git_calls.exists(), result.stderr
    if prefetched:
        assert result.returncode == 0, result.stderr
        assert (tmp_path / "build/blasfeo-loaded").read_text() == "yes"
        assert (tmp_path / "build/hpipm-loaded").read_text() == "yes"
    else:
        assert result.returncode != 0
        assert "not present" in result.stderr or "not been populated" in result.stderr


@pytest.mark.parametrize("script", sorted(ROOT.rglob("*.sh")))
def test_shell_syntax(script):
    result = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
