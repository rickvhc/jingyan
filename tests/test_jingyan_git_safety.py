from __future__ import annotations

import inspect
import json
import os
import shlex
import signal
import subprocess
import sys
import tempfile
import time
import types
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import jingyan
import jingyan_repository_git


class GitSafetyTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name).resolve()

    def module(self):
        return jingyan_repository_git

    @unittest.skipUnless(sys.platform == "darwin", "Tests the macOS developer tool shim")
    def test_missing_apple_toolchain_never_executes_usr_bin_git_stub(self):
        with patch("jingyan_repository_git.subprocess.run", side_effect=subprocess.CalledProcessError(1, [])) \
                as select, patch("jingyan_repository_git.subprocess.Popen") as launch:
            runner = jingyan_repository_git.GitCommand()
            self.assertFalse(runner.available())
            with self.assertRaisesRegex(ValueError, "Git unavailable"):
                runner.command(["init"])
        self.assertEqual(select.call_args.args[0], ["/usr/bin/xcode-select", "--print-path"])
        self.assertEqual(select.call_args.kwargs["cwd"], "/")
        launch.assert_not_called()

    @unittest.skipUnless(sys.platform == "darwin", "Tests the macOS developer tool shim")
    def test_apple_toolchain_resolves_the_real_git_executable(self):
        developer = self.home / "Developer"
        executable = developer / "usr/bin/git"
        executable.parent.mkdir(parents=True)
        executable.write_text("#!/bin/sh\nprintf 'git version 2.50.0\\n'\n", encoding="utf-8")
        executable.chmod(0o700)
        selection = subprocess.CompletedProcess([], 0, stdout=f"{developer}\n")
        with patch("jingyan_repository_git.subprocess.run", return_value=selection):
            runner = jingyan_repository_git.GitCommand()
        self.assertTrue(runner.available())
        self.assertEqual(runner.command(["--version"])[0], str(executable))

    def test_git_timeout_terminates_children_holding_output_pipes(self) -> None:
        runtime = self.module()
        executable = self.home / "git-wrapper"
        entered = self.home / "child-entered"
        marker = self.home / "child-survived-timeout"
        child_code = "import json, os, pathlib, time; "
        child_code += "deadline = time.monotonic() + 1.5; "
        child_code += "pathlib.Path(" + repr(str(entered)) + ").write_text(json.dumps("
        child_code += "{'pid': os.getpid(), 'group': os.getpgrp(), 'session': os.getsid(0), "
        child_code += "'survival_delay': 1.5})); time.sleep(max(0, deadline - time.monotonic())); "
        child_code += "pathlib.Path(" + repr(str(marker)) + ").touch()"
        executable.write_text(
            "#!/bin/sh\n" + shlex.quote(sys.executable) + " -c " + shlex.quote(child_code)
            + " &\nwait\n", encoding="utf-8",
        )
        executable.chmod(0o700)
        runner = runtime.GitCommand(executable=executable, timeout=1)
        with self.ready_child_process(entered) as readiness:
            with self.assertRaisesRegex(ValueError, "timed out"):
                runner.run(["status"], self.home)
        self.assertTrue(entered.exists(), "the descendant must enter before timeout to test termination")
        self.assertEqual(readiness["group"], readiness["wrapper_pid"])
        self.assertLess(time.monotonic() - readiness["started"], 1.5,
                        "Git timeout must bound inherited output pipes")
        survival_deadline = readiness["started"] + readiness["survival_delay"] + 0.1
        time.sleep(max(0, survival_deadline - time.monotonic()))
        self.assertFalse(marker.exists(), "Git timeout must terminate subprocess children too")

    def test_git_timeout_bounded_when_child_detaches_with_inherited_output(self) -> None:
        runtime = self.module()
        executable = self.home / "detached-git-wrapper"
        entered = self.home / "wrapper-entered"
        detached = self.home / "detached-child-entered"
        child_code = "import json, os, pathlib, time; os.setsid(); pathlib.Path(" + repr(str(detached))
        child_code += ").write_text(json.dumps({'pid': os.getpid(), 'group': os.getpgrp(), "
        child_code += "'session': os.getsid(0)})); time.sleep(3)"
        executable.write_text(
            "#!/bin/sh\n: > " + shlex.quote(str(entered)) + "\n" + shlex.quote(sys.executable)
            + " -c " + shlex.quote(child_code) + " &\nwait\n", encoding="utf-8",
        )
        executable.chmod(0o700)
        runner = runtime.GitCommand(executable=executable, timeout=1)
        with self.ready_child_process(detached) as readiness:
            with self.assertRaisesRegex(ValueError, "timed out"):
                runner.run(["status"], self.home)
        self.assertTrue(entered.exists(), "the detached-output fixture must actually execute")
        self.assertTrue(detached.exists(), "the detached child must actually escape the process group")
        self.assertEqual(readiness["group"], readiness["pid"])
        self.assertEqual(readiness["session"], readiness["pid"])
        self.assertNotEqual(readiness["group"], readiness["wrapper_pid"])
        os.kill(readiness["pid"], 0)
        self.assertLess(time.monotonic() - readiness["started"], 1.5,
                        "escaped child output must not defeat timeout")

    @contextmanager
    def ready_child_process(self, entered: Path):
        original_process = subprocess.Popen
        readiness = {}

        def spawn(*arguments, **options):
            process = original_process(*arguments, **options)

            def cleanup():
                if process.poll() is None:
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                if readiness:
                    try:
                        os.kill(readiness["pid"], signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                process.wait(timeout=1)

            self.addCleanup(cleanup)
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                if entered.exists():
                    try:
                        readiness.update(json.loads(entered.read_text()))
                        break
                    except json.JSONDecodeError:
                        pass
                self.assertIsNone(process.poll(), "fixture wrapper exited before child readiness")
                time.sleep(0.01)
            self.assertTrue(readiness, "fixture child must become ready before timing the runner")
            readiness.update(wrapper_pid=process.pid, started=time.monotonic())
            return process

        with patch("subprocess.Popen", side_effect=spawn):
            yield readiness

    def test_lock_rejects_special_file_before_entering_body(self):
        if not hasattr(os, "mkfifo"):
            self.skipTest("FIFO unavailable")
        path = self.home / "special-lock"
        os.mkfifo(path)
        with self.assertRaisesRegex(ValueError, "regular file"):
            with jingyan._exclusive_file_lock(path):
                self.fail("A FIFO cannot be a management lock")

    def test_windows_lock_adapter_uses_one_byte_and_releases_it(self):
        path = self.home / "windows-lock"
        locked = []
        adapter = types.SimpleNamespace(
            LK_LOCK=1, LK_UNLCK=2,
            locking=lambda descriptor, operation, length: locked.append((operation, length)),
        )
        with patch.dict(sys.modules, {"msvcrt": adapter}), patch.object(jingyan.os, "name", "nt"):
            with jingyan._exclusive_file_lock(path):
                self.assertEqual(locked, [(1, 1)])
        self.assertEqual(locked, [(1, 1), (2, 1)])
        self.assertEqual(path.read_bytes(), b"\0")

    def test_windows_git_adapter_has_portable_paths_and_noninteractive_process_flags(self) -> None:
        runtime = self.module()
        self.assertIn("windows", inspect.signature(runtime.GitCommand).parameters)
        runner = runtime.GitCommand(windows=True, executable=Path("C:/Git/bin/git.exe"))
        with patch("jingyan_repository_git.shutil.which", return_value="C:/Windows/System32/ssh.exe"):
            command = runner.command(["status"])
        self.assertEqual(command[0], "C:/Git/bin/git.exe")
        self.assertFalse(any("/usr/bin/" in value or "/dev/null" in value for value in command))
        self.assertFalse(any("osxkeychain" in value for value in command))
        self.assertIn("credential.interactive=false", command)
        self.assertNotIn("GIT_CONFIG_GLOBAL", runner.environment())
        self.assertEqual(runner.environment()["GIT_TERMINAL_PROMPT"], "0")
        options = runner.process_options()
        self.assertIn("creationflags", options)
        self.assertNotIn("start_new_session", options)

    def test_windows_execution_adapter_redirects_files_and_terminates_tree_without_shell(self) -> None:
        runtime = self.module()
        runner = runtime.GitCommand(windows=True, executable=Path("C:/Git/bin/git.exe"))
        process = types.SimpleNamespace(returncode=0, pid=12345, wait=lambda timeout: 0)

        def launch(command, **options):
            self.assertIn("creationflags", options)
            self.assertNotIn("start_new_session", options)
            self.assertEqual(options["stdin"], subprocess.DEVNULL)
            options["stdout"].write(b"fixture output\n")
            return process

        with patch("jingyan_repository_git.subprocess.Popen", side_effect=launch):
            self.assertEqual(runner.run(["status"], self.home), "fixture output")
        with patch("jingyan_repository_git.subprocess.run") as terminate:
            runner.terminate(process)
        self.assertEqual(terminate.call_args.args[0], ["taskkill", "/PID", "12345", "/T", "/F"])
        self.assertNotIn("shell", terminate.call_args.kwargs)
