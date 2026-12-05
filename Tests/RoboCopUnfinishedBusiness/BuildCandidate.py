#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Build a private exact-build candidate and synthetic checks; never start games."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "script"))
import build
from trainer_distribution import module_fingerprint, prepare_build_root


def require_unmapped(path):
    if not path.exists():
        return
    result = subprocess.run(["lsof", "-t", str(path)], capture_output=True)
    # lsof's documented no-match status is 1. A process match, tool error,
    # warning, or otherwise ambiguous output never authorizes replacement.
    if result.returncode != 1 or result.stdout or result.stderr:
        raise RuntimeError("Geladene Bibliothek oder unklare Prozessprüfung; vorhandenen Prüfkandidaten nicht überschreiben: " + str(path))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, required=True)
    parser.add_argument("--profile", help="Exact original profile ID; defaults to the module's first profile")
    parser.add_argument("--stage", action="store_true", help="Use the one short-lived exchange candidate")
    parser.add_argument("--build-dir", type=Path, default=Path.home() / "Library/Developer/TrainerDock")
    args = parser.parse_args()
    source = ROOT / "Modules/robocop-unfinished-business/Sources"
    config = json.loads((source.parent / "Build.json").read_text())
    manifest = json.loads((source.parent / "Module.json").read_text())
    expected_source = module_fingerprint(source.parent)
    profile_id = args.profile or manifest["profiles"][0]["id"]
    profile = next(p for p in manifest["profiles"] if p["id"] == profile_id)
    if build.module_architectures(config) != ["arm64"] or profile.get("architecture", "arm64") != "arm64":
        raise ValueError("Dieser private Prüfer ist ausschließlich für das gebundene arm64-Original bestimmt.")
    # Validate original identity/integrity and every instruction guard before
    # compiling any candidate. No disabled product profile is changed on disk.
    build.run([sys.executable, "-B", ROOT / "Tests/RoboCopUnfinishedBusiness/BuildContract.py",
               args.game, "--profile", profile_id, "--allow-disabled"])
    build_root = build.external_build_path(args.build_dir)
    prepare_build_root(build_root)
    out = build_root / "Tests/RoboCopUnfinishedBusiness"
    if args.stage:
        out = out / "Exchange"
    out.mkdir(parents=True, exist_ok=True)
    runtime = out / "Trainer.dylib"
    require_unmapped(runtime)
    objects = {}
    includes = [source, ROOT / "ModuleSDK"]
    paths = [*(source / name for name in config["sources"]),
             *(ROOT / "ModuleSDK" / name for name in config.get("sdkSources", [])),
             ROOT / "ModuleSDK/MHTProtocol.m"]
    for path in paths:
        obj = out / (path.name + ".o")
        build.compile_object(path, obj, includes, config.get("defines", []))
        objects[path.name] = obj
    build.link(list(objects.values()), runtime, True, config.get("undefinedSymbols", []))
    build.run(["codesign", "--force", "--sign", "-", "--timestamp=none", runtime])
    environment = {key: value for key, value in os.environ.items() if not key.startswith("MHT_")}
    environment["MHT_PROFILE"] = profile_id
    environment["MHT_SELECTION"] = json.dumps({"features": {}})
    checks = [("BridgeTests", ROOT / "Tests/BridgeTests.m", False),
              ("HiDPITests", ROOT / "Tests/HiDPITests.m", False),
              ("NativeContractTests", ROOT / config["nativeContractTests"], False)]
    checks += [("StandaloneContract" + str(i), ROOT / name, True)
               for i, name in enumerate(config.get("standaloneContractTests", []))]
    for name, path, standalone in checks:
        if ROOT / "Tests" not in path.resolve().parents:
            raise ValueError("Prüfquellen müssen unter Tests liegen.")
        obj = out / (name + ".o")
        build.compile_object(path, obj, includes, config.get("defines", []))
        if standalone:
            selected = []
        elif name == "BridgeTests":
            selected = [objects[n] for n in ("GameBridge.m", "TrainerFeatures.m", "SelectionSettings.m",
                                             "OverlaySettings.m", "TrainerMaterial.m", "MHTProtocol.m")]
        else:
            selected = [obj for filename, obj in objects.items() if filename != "Runtime.m"]
        executable = out / name
        build.link([obj, *selected], executable)
        build.run([executable], env=environment)
    renderer = config.get("rendererTests")
    if renderer:
        renderer_path = (ROOT / renderer).resolve()
        if ROOT / "Tests" not in renderer_path.parents:
            raise ValueError("Rendererprüfung muss unter Tests liegen.")
        renderer_object = out / "RendererTests.o"
        build.compile_object(renderer_path, renderer_object, includes, config.get("defines", []))
        renderer_tool = out / "RendererTests"
        build.link([renderer_object], renderer_tool)
        renderer_environment = {key: value for key, value in os.environ.items()
                                if not key.startswith("MHT_") and key != "DYLD_INSERT_LIBRARIES"}
        build.run_renderer_check(renderer_tool, renderer_environment)
    # The private candidate configuration is exact-build only. Creating it
    # neither starts a process nor promotes the disabled product profile.
    profile["enabled"] = True
    private = dict(schemaVersion=1, app=dict(name=manifest["name"],
        bundleIdentifier="local.trainerdock.test.robocop-unfinished-business",
        version=manifest["version"], build="1"), profiles=[profile])
    private_configuration = out / "TrainerConfig.json"
    private_configuration.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    check_object = out / "ProfileCheck.o"
    build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness/ProfileCheck.m", check_object, includes)
    check_tool = out / "ProfileCheck"
    build.link([check_object, objects["GameProfile.m"]], check_tool)
    build.run([check_tool, args.game, private_configuration, profile_id])
    # This optional runtime observer is a separate private test library. Prove
    # every unresolved product symbol against the exact candidate before linking;
    # neither this helper nor its sources enter the product Build.json.
    probe_symbols = ("_UBResolveNativeAPI", "_MTReadMemory", "_MTLoadConfiguration", "_MTFindProfile",
                     "_MTCurrentProcessMatches", "_MHTDecodeMessage", "_MHTMatchesSession", "_MHTStateNotification")
    exported = {line.split()[-1] for line in subprocess.check_output(
        ["xcrun", "nm", "-gU", str(runtime)], text=True).splitlines() if line.split()}
    if not set(probe_symbols) <= exported:
        raise ValueError("Privater Nur-Lese-Prüfer benötigt konkrete Exports dieser geprüften Runtime.")
    probe_object = out / "IngameReadback.o"
    build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness/IngameReadback.m", probe_object,
                         [*includes, ROOT / "Core"])
    probe = out / "IngameReadback.dylib"
    require_unmapped(probe)
    build.link([probe_object], probe, True, undefined_symbols=probe_symbols)
    build.run(["codesign", "--force", "--sign", "-", "--timestamp=none", probe])
    build.run(["codesign", "--verify", "--strict", probe])
    readback_path_object = out / "ReadbackPathTests.o"
    build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness/ReadbackPathTests.m",
                         readback_path_object, includes)
    readback_path_test = out / "ReadbackPathTests"
    build.link([readback_path_object], readback_path_test)
    build.run([readback_path_test])
    launcher_object = out / "Launch.o"
    build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness/Launch.m", launcher_object,
                         [*includes, ROOT / "Core"])
    launcher = out / "Launch"
    build.link([launcher_object, objects["GameProfile.m"]], launcher)
    refused = subprocess.run([str(launcher)], capture_output=True)
    if refused.returncode != 2 or refused.stdout:
        raise RuntimeError("Privater Starthelfer muss ohne ausdrückliches Startflag sofort ablehnen.")
    print("PASS: privater Starthelfer ohne Startflag abgewiesen; keine Spiel-/Dateiaktion angefordert.")
    launch_test_object = out / "LaunchContractTests.o"
    build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness/LaunchContractTests.m", launch_test_object,
                         [*includes, ROOT / "Core"])
    launch_test = out / "LaunchContractTests"
    build.link([launch_test_object, objects["GameProfile.m"]], launch_test)
    build.run([launch_test, runtime, probe, check_tool])
    # The scoped control sender never receives a live session in a build check.
    # Its contract TU replaces the send endpoint with abort before exercising
    # path validation, catalog bounds and the exclusion of one-shot commands.
    for name in ("Control", "ControlContractTests"):
        control_object = out / (name + ".o")
        build.compile_object(ROOT / "Tests/RoboCopUnfinishedBusiness" / (name + ".m"),
                             control_object, includes, config.get("defines", []))
        tool = out / name
        build.link([control_object, objects["MHTProtocol.m"], objects["TrainerFeatures.m"]], tool)
        if name == "ControlContractTests":
            build.run([tool])
        else:
            refused = subprocess.run([str(tool)], capture_output=True)
            if refused.returncode != 2 or refused.stdout:
                raise RuntimeError("Privater Steuerhelfer muss ohne Sitzung und Aktion sofort ablehnen.")
            print("PASS: privater Steuerhelfer ohne Sitzung/Aktion abgewiesen; keine Nachricht gesendet.")
    build.run(["codesign", "--verify", "--strict", runtime])
    if module_fingerprint(source.parent) != expected_source:
        raise RuntimeError("Produktquellen oder Originalprofil haben sich während des privaten Prüfbuilds geändert; erneut prüfen.")
    print("PASS: privater Unfinished-Business-Kandidat, Originalbindung und synthetische Prüfungen. Kein Spiel gestartet.")


if __name__ == "__main__":
    main()
