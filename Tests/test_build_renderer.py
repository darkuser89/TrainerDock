# SPDX-License-Identifier: GPL-3.0-only
"""Missing test hardware may be explicit; actual renderer failures remain fatal."""
import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "script"))
import build
from build import run_renderer_check


class RendererExitPolicy(unittest.TestCase):
    def invoke(self, code, permission=None):
        env = {} if permission is None else {"TRAINERDOCK_ALLOW_MISSING_TEST_GPU": permission}
        with patch("build.subprocess.run", return_value=subprocess.CompletedProcess(["fixture"], code)):
            with contextlib.redirect_stdout(io.StringIO()) as output:
                run_renderer_check(Path("fixture"), env)
            return output.getvalue()

    def test_success_needs_no_exception(self):
        self.assertEqual(self.invoke(0), "")

    def test_no_local_hardware_still_fails(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke(77)

    def test_explicit_missing_hardware_is_not_a_pass(self):
        self.assertIn("NOT RUN", self.invoke(77, "1"))

    def test_real_failure_and_signal_cannot_be_skipped(self):
        for code in (1, 2, -6):
            with self.subTest(code=code), self.assertRaises(subprocess.CalledProcessError):
                self.invoke(code, "1")

    def test_permission_is_explicit(self):
        for permission in ("0", "true", ""):
            with self.subTest(permission=permission), self.assertRaises(subprocess.CalledProcessError):
                self.invoke(77, permission)


class RendererBuildPaths(unittest.TestCase):
    def check_build_path(self, with_support):
        # Run the actual module packaging/test orchestration with existing native
        # objects, replacing compiler/process endpoints only. No product or game
        # is built, loaded or executed by this Python regression test.
        with tempfile.TemporaryDirectory(prefix="trainerdock-renderer-contract-", dir="/private/tmp") as raw:
            root = Path(raw)
            module = root / "Modules/fixture"
            source = module / "Sources"
            tests = root / "Tests"
            stage, products = root / "Stage", root / "Products"
            for directory in (source, tests, stage, products):
                directory.mkdir(parents=True, exist_ok=True)
            (source / "LICENSE").write_text("Synthetic test fixture only\n")
            (tests / "Renderer.m").write_text("// GPU fixture\n")
            (tests / "Native.m").write_text("// CPU fixture\n")
            config = dict(sourceRoot="Sources", family="RendererContractFixture",
                          sources=["TrainerFeatures.m", "Runtime.m"], catalogSources=["TrainerFeatures.m"],
                          nativeContractTests="Tests/Native.m", rendererTests="Tests/Renderer.m")
            if with_support:
                (tests / "Support.m").write_text("// Synthetic renderer API\n")
                config["testSupportSources"] = ["Tests/Support.m"]
            manifest = dict(id="fixture", name="Renderer fixture", version="1.0.0", profiles=[dict(id="fixture")])
            (module / "Build.json").write_text(json.dumps(config))
            (module / "Module.json").write_text(json.dumps(manifest))
            objects = {name: stage / (name + ".o") for name in config["sources"]}
            inherited = {"MHT_MODULE": "foreign-session", "DYLD_INSERT_LIBRARIES": "/foreign/runtime.dylib",
                         "TRAINERDOCK_ALLOW_MISSING_TEST_GPU": "1", "RENDERER_SENTINEL": "preserved"}
            with patch.object(build, "ROOT", root), patch.dict(build.os.environ, inherited, clear=True), \
                 patch.object(build, "compile_object"), patch.object(build, "link") as link, \
                 patch.object(build, "run") as run, patch.object(build, "run_renderer_check") as renderer, \
                 patch.object(build.subprocess, "check_output", return_value=b"[]"):
                build.trainer(module, products, stage, stage / "Protocol.o", native_objects=objects)
            renderer.assert_called_once()
            executable, environment = renderer.call_args.args
            self.assertEqual(executable, stage / "RendererTests")
            self.assertNotIn("MHT_MODULE", environment)
            self.assertEqual(environment["RENDERER_SENTINEL"], "preserved")
            self.assertEqual(environment["TRAINERDOCK_ALLOW_MISSING_TEST_GPU"], "1")
            fixture = stage / "RendererFixture.dylib"
            fixture_links = [call for call in link.call_args_list if call.args[1] == fixture]
            if with_support:
                self.assertEqual(len(fixture_links), 1)
                self.assertTrue(fixture_links[0].args[2])
                self.assertEqual(environment["DYLD_INSERT_LIBRARIES"],
                                 str(products / "fixture.mhtmodule/Trainer.dylib") + ":" + str(fixture))
            else:
                self.assertEqual(fixture_links, [])
                self.assertNotIn("DYLD_INSERT_LIBRARIES", environment)
            # CPU/native/HiDPI checks must keep the strict endpoint even when the
            # renderer alone is allowed to explicitly report missing hardware.
            strict_executables = {Path(call.args[0][0]).name for call in run.call_args_list}
            self.assertIn("fixture-NativeContractTests", strict_executables)
            self.assertIn("fixture-HiDPITests", strict_executables)
            self.assertNotIn("RendererTests", strict_executables)

    def test_self_contained_renderer_has_no_fixture_or_inherited_injection(self):
        self.check_build_path(with_support=False)

    def test_existing_renderer_keeps_its_exact_runtime_and_support_fixture(self):
        self.check_build_path(with_support=True)


if __name__ == "__main__":
    unittest.main()
