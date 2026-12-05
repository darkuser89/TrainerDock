#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Read the exact original identity, hashes and native symbols; never launch it."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tests/Control"))
from BinaryMap import Mach

SOURCE = ROOT / "Modules/robocop-unfinished-business/Sources"
EXPECTED_UUID = "3F56FBEA-0177-3DA9-B2B8-9EF775C297BC"
EXPECTED_BUNDLE = "com.nacon.robocopunfinishedbusinesssteam"
EXPECTED_EXECUTABLE = "RoboCopUnfinishedBusiness"
EXPECTED_STEAM_BUILD = "27096891"
REQUIRED_GUARDS = set("""
gameThreadCall weakAssign weakGet isA getPlayer getController getComponent healthClass
weaponComponentClass rifleClass getMovement getWeapon getProgression setCanBeDamaged heal
getClipCapacity setSkillPoints addXP getViewport setCapture setLock setHide setPrecision
cursorLock cursorShow cursorType ignoreMove ignoreLook releaseCapture focusViewport getGameInstance
worldIsGame getNetMode fppRifleClass aiControllerClass attributeClass actorWorld getAttributes
getWorldSettings getActors freeMemory oneHitEnabled infiniteAmmoEnabled fillClip getFireRate
getHitDamage getTime setTime getXPRequired atMaxLevel oneHitSlotRead reserveFlagRead magazineGateRead
spreadGateRead recoilGateRead defenseRead actorTimeRead xpBonusRead xpAttributeValue fppConfigLayout
attributeOffsetRead gameThreadClass gameThreadInstance getComponentClassArgument getActorsClassArgument
defenseMultiplierRead mouseShowRead mouseShowSetter focusStringWrite focusStringRead macApplicationRead
slateCurrentRead cursorPrecisionRead cursorRectWrite
""".split())


def require(value, message):
    if not value:
        raise ValueError(message)


def check_integrity(app, profile):
    checks = profile.get("fileChecks", [])
    complete = profile.get("signatureScope") == "sha256-original"
    if complete:
        require(profile.get("integrityApproval") == "user-confirmed-steam-original",
                "Vollständige Originalprüfung benötigt die konkrete Nutzerfreigabe.")
        require(profile.get("steamBuildId") == EXPECTED_STEAM_BUILD,
                "Originalfreigabe gehört nicht zum erfassten Steam-Build.")
        files = profile.get("integrityFiles", [])
        require(isinstance(files, list) and files and len(set(files)) == len(files),
                "Unvollständige oder doppelte Originalliste.")
        require(set(files) == {entry["path"] for entry in checks},
                "Nicht jede Originaldatei besitzt vollständige Prüfabschnitte.")
        require({"Contents/Info.plist", "Contents/MacOS/" + EXPECTED_EXECUTABLE} <= set(files),
                "Hauptprogramm und Info.plist fehlen in der vollständigen Originalprüfung.")
    else:
        require(profile.get("signatureScope") in (None, "bundle"),
                "Dieser Prüfer besitzt keinen Ersatzweg für eine ungeprüfte Signaturvariante.")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    original_root = app.resolve()
    files = sorted({entry["path"] for entry in checks})
    for relative in files:
        path = Path(relative)
        require(not path.is_absolute() and ".." not in path.parts and path.parts,
                "Ungültiger Originaldateipfad.")
        original = (original_root / path).resolve()
        require(original_root in original.parents and original.is_file(),
                "Originaldatei fehlt oder führt aus dem Spielbundle.")
        chunks = sorted((entry for entry in checks if entry["path"] == relative), key=lambda entry: entry["offset"])
        size = original.stat().st_size
        position = 0
        with original.open("rb") as stream:
            for entry in chunks:
                offset, length = entry["offset"], entry["length"]
                require(type(offset) is int and type(length) is int and offset >= 0 and 0 < length <= 8 * 1024 * 1024,
                        "Ungültige Originalabschnittsgrenzen.")
                require(entry["fileSize"] == size and offset <= size and length <= size - offset,
                        "Originaldateigröße oder Abschnittsgrenzen geändert.")
                require(not complete or offset == position, "Lücke oder Überlappung in der Originalprüfung.")
                stream.seek(offset)
                data = stream.read(length)
                require(len(data) == length and hashlib.sha256(data).hexdigest() == entry["sha256"],
                        "Originalbytes stimmen nicht überein: " + relative)
                position = offset + length
        require(not complete or position == size, "Originaldatei nicht vollständig gebunden: " + relative)


def read_symbols(executable, wanted):
    result = {}
    process = subprocess.Popen(["xcrun", "nm", "-arch", "arm64", "-n", str(executable)],
                               text=True, stdout=subprocess.PIPE)
    for line in process.stdout:
        fields = line.split(maxsplit=2)
        if len(fields) != 3 or fields[2].strip() not in wanted or not re.fullmatch(r"[0-9a-fA-F]+", fields[0]):
            continue
        name, address = fields[2].strip(), int(fields[0], 16)
        require(name not in result or result[name] == address, "Mehrdeutiges Originalsymbol: " + name)
        result[name] = address
    require(process.wait() == 0, "Originalsymboltabelle konnte nicht gelesen werden.")
    require(set(result) == wanted, "Originalsymbole fehlen: " + ", ".join(sorted(wanted - result.keys())))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--profile")
    parser.add_argument("--allow-disabled", action="store_true", help="Nur Offlineprüfung des gesperrten Entwicklungsprofils")
    args = parser.parse_args()
    manifest = json.loads((SOURCE.parent / "Module.json").read_text())
    profile_id = args.profile or manifest["profiles"][0]["id"]
    profile = next(entry for entry in manifest["profiles"] if entry["id"] == profile_id)
    require(profile["enabled"] or args.allow_disabled, "Produktprofil bleibt bis zur belegten Anbindung gesperrt.")
    require(profile["bundleIdentifier"] == EXPECTED_BUNDLE and profile["executable"] == EXPECTED_EXECUTABLE
            and profile["uuids"] == [EXPECTED_UUID] and profile.get("architecture", "arm64") == "arm64"
            and profile["version"] == "0.0.7", "Profil ist nicht die unabhängig erfasste Originalidentität.")
    info = plistlib.loads((args.app / "Contents/Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == EXPECTED_BUNDLE and info.get("CFBundleExecutable") == EXPECTED_EXECUTABLE
            and info.get("CFBundleShortVersionString") == "0.0.7" and str(info.get("CFBundleVersion")) == "7",
            "Anderer Originalbuild; keine automatische Freigabe.")
    executable = args.app / "Contents/MacOS" / EXPECTED_EXECUTABLE
    identity = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(executable)], text=True)
    require(re.fullmatch(r"UUID: " + EXPECTED_UUID + r" \(arm64\) .+\n?", identity),
            "Original-UUID oder Architektur weicht ab.")
    check_integrity(args.app, profile)
    header = (SOURCE / "UnfinishedBusinessBindings.h").read_text()
    require(re.search(r'#define\s+UB_EXPECTED_UUID\s+@?"' + EXPECTED_UUID + r'"', header)
            and re.search(r'#define\s+UB_EXPECTED_BUNDLE\s+@?"' + EXPECTED_BUNDLE + r'"', header),
            "Runtime und Profil binden nicht dieselbe Originalidentität.")
    guards = [(name, int(address, 16), bytes(int(value, 16) for value in re.findall(r"0x[0-9a-fA-F]+", raw)), symbol, int(offset, 0))
              for name, address, raw, symbol, offset in re.findall(
                  r'\{\s*"([^"\n]+)"\s*,\s*(0x[0-9a-fA-F]+)(?:ULL|UL|U)?\s*,\s*\{([^}]+)\}\s*,\s*"([^"\n]+)"\s*,\s*(0x[0-9a-fA-F]+|\d+)\s*\}', header)]
    globals_ = [(name, int(address, 16), symbol) for name, address, symbol in re.findall(
        r'\{\s*"([^"\n]+)"\s*,\s*(0x[0-9a-fA-F]+)(?:ULL|UL|U)?\s*,\s*"([^"\n]*)"\s*\}', header)]
    require(len(guards) >= len(REQUIRED_GUARDS) and len({entry[0] for entry in guards}) == len(guards)
            and REQUIRED_GUARDS <= {entry[0] for entry in guards} and all(len(entry[2]) == 16 for entry in guards),
            "Native Originalprüfungen fehlen, sind doppelt oder besitzen die falsche Länge.")
    require(len(globals_) == 4 and {entry[0] for entry in globals_} == {"worldSlot", "macApplicationSlot", "slateSlot", "oneHitSlot"},
            "Vier unabhängig gebundene Originalglobals erforderlich.")
    symbols = read_symbols(executable, {entry[3] for entry in guards} | {entry[2] for entry in globals_ if entry[2]})
    mach = Mach(executable)
    for name, address, expected, symbol, offset in guards:
        require(symbols[symbol] + offset == address, "Originalsymbol/Innenstelle stimmt nicht überein: " + name)
        require(mach.raw(address, len(expected)) == expected, "Originalinstruktionen stimmen nicht überein: " + name)
    for name, address, symbol in globals_:
        if symbol:
            require(symbols[symbol] == address, "Originalglobal stimmt nicht überein: " + name)
        else:
            require(name == "oneHitSlot", "Unbenanntes Originalglobal ohne eigenen belegten Verbraucher.")
            consumer = next(entry[1] for entry in guards if entry[0] == "oneHitSlotRead")
            adrp, load = mach.words(consumer, consumer + 8)
            require(adrp & 0x9f000000 == 0x90000000 and load & 0xffc00000 == 0xf9400000
                    and adrp & 31 == (load >> 5) & 31, "One-Hit-Global besitzt nicht das belegte ADRP-/LDR-Paar.")
            immediate = (((adrp >> 5) & 0x7ffff) << 2) | ((adrp >> 29) & 3)
            if immediate & (1 << 20):
                immediate -= 1 << 21
            resolved = (consumer & ~4095) + (immediate << 12) + ((load >> 10) & 4095) * 8
            require(resolved == address, "One-Hit-Slot stimmt nicht mit seinem tatsächlichen Originalverbraucher überein.")
    print(f"PASS: Originalidentität/-integrität, {len(guards)} einzelne Instruktions-/Symbolbindungen und vier Globals; kein Spiel gestartet.")


if __name__ == "__main__":
    main()
