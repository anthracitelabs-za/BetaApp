"""Fail closed if the scanner's backup exclusions are missing in source or APK."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "android/app/src/main"
ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def exclusions(node):
    require(all(child.tag == "exclude" and child.get("path") == "." for child in node),
            "Backup policy must contain only full-domain exclusions")
    require({child.get("domain") for child in node} == DOMAINS, "Backup domain coverage is incomplete")


def verify(manifest, backup, extraction, references=None):
    app = ET.fromstring(manifest).find("application")
    require(app is not None, "Application manifest missing")
    require(app.get(ANDROID + "allowBackup") == "false", "Android backup enabled")
    expected = references or {
        "fullBackupContent": {"@xml/scanner_backup_rules"},
        "dataExtractionRules": {"@xml/scanner_data_extraction_rules"},
    }
    for attribute, values in expected.items():
        require(app.get(ANDROID + attribute) in values, f"Invalid {attribute}")
    legacy = ET.fromstring(backup)
    require(legacy.tag == "full-backup-content", "Wrong legacy backup root")
    exclusions(legacy)
    modern = ET.fromstring(extraction)
    require(modern.tag == "data-extraction-rules", "Wrong extraction rules root")
    require([child.tag for child in modern] == ["cloud-backup", "device-transfer"],
            "Cloud backup or device transfer policy missing")
    for child in modern:
        exclusions(child)


def verify_source():
    verify((SOURCE / "AndroidManifest.xml").read_text(),
           (SOURCE / "res/xml/scanner_backup_rules.xml").read_text(),
           (SOURCE / "res/xml/scanner_data_extraction_rules.xml").read_text())


def verify_apk(apk):
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
    analyzer = sdk / "cmdline-tools/latest/bin/apkanalyzer"
    aapt = sdk / "build-tools/36.0.0/aapt2"
    def run(*args):
        return subprocess.check_output([str(a) for a in args], text=True)

    resources = run(aapt, "dump", "resources", apk)
    references = {}
    xml = {}
    for attribute, name in (("fullBackupContent", "scanner_backup_rules"),
                            ("dataExtractionRules", "scanner_data_extraction_rules")):
        match = re.search(r"(?m)^\s*resource (0x[0-9a-fA-F]+) (?:[^:\s]+:)?xml/" + name + r"\b[^\n]*\n((?:[ \t]+(?!resource\b|type\b|Package\b)[^\n]*\n?)*)", resources)
        require(match is not None, f"Missing compiled resource {name}")
        resource_id = match.group(1)
        path = re.search(r"\bres/[^\s)]+\.xml\b", match.group(2))
        require(path is not None, f"Missing compiled resource path {name}")
        xml[attribute] = run(analyzer, "resources", "xml", "--file", "/" + path.group(0), apk)
        references[attribute] = {"@xml/" + name, "@" + resource_id, "@ref/" + resource_id, resource_id}
    verify(run(analyzer, "manifest", "print", apk),
           xml["fullBackupContent"], xml["dataExtractionRules"], references)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", nargs="?", const=str(ROOT / "build/app/outputs/flutter-apk/app-release.apk"))
    args = parser.parse_args()
    verify_source()
    if args.apk:
        verify_apk(Path(args.apk))
    print("Android backup policy verified")
