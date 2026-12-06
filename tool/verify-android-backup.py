"""Check the effective backup policy, using XML decoded from the built APK."""
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile

ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}
RESOURCES = (
    ("fullBackupContent", "scanner_backup_rules"),
    ("dataExtractionRules", "scanner_data_extraction_rules"),
)
LIMIT = 16 * 1024 * 1024


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_exclusions(element):
    require(element is not None, "Missing backup section")
    require(all(child.tag == "exclude" for child in element), "Unexpected backup inclusion")
    excluded = {item.get("domain") for item in element if item.get("path") in {".", "./"}}
    require(excluded == DOMAINS, "Backup exclusions do not cover every domain")


def resolve_resource(application, attribute, name, table):
    # Match the named resource and its manifest ID; only the file path may be shortened.
    header = re.compile(r"^\s*resource (0x[0-9a-fA-F]{8}) (?:[\w.]+:)?xml/" + re.escape(name) + r"(?=\s|$)")
    lines = table.splitlines()
    matches = [(index, header.match(line)) for index, line in enumerate(lines) if header.match(line)]
    require(len(matches) == 1, "Missing or ambiguous compiled resource: " + name)
    index, match = matches[0]
    values = []
    for line in lines[index + 1:]:
        if re.match(r"^\s*(?:resource |type |Package )", line):
            break
        if line.strip():
            values.append(line.strip())
    file_value = re.fullmatch(r"\(\)\s+\(file\)\s+(res/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_.-]+\.xml)(?:\s+type=XML)?", values[0]) if len(values) == 1 else None
    require(file_value is not None, "Unexpected file or configuration for " + name)
    value = application.get(ANDROID + attribute, "")
    allowed = {"@xml/" + name, "@ref/" + match.group(1), "@" + match.group(1)}
    require(value in allowed, "Unexpected compiled resource for " + attribute + ": " + value)
    return file_value.group(1)


def resolve_paths(manifest, table):
    application = manifest.find("application")
    require(application is not None, "Missing application")
    require(application.get(ANDROID + "allowBackup") == "false", "Backup is enabled")
    require(application.get(ANDROID + "usesCleartextTraffic") == "false", "Cleartext traffic is enabled")
    paths = [resolve_resource(application, attr, name, table) for attr, name in RESOURCES]
    require(len(set(paths)) == len(paths), "Backup resources share a compiled path")
    return paths


def verify_rules(legacy, extraction):
    require(legacy.tag == "full-backup-content", "Wrong legacy backup root")
    verify_exclusions(legacy)
    require(extraction.tag == "data-extraction-rules", "Wrong extraction root")
    verify_exclusions(extraction.find("cloud-backup"))
    verify_exclusions(extraction.find("device-transfer"))
    print("Verified compiled Android backup and device-transfer exclusions")


def tool_output(*command):
    data = subprocess.check_output(command)
    require(len(data) <= LIMIT, "Decoded APK metadata is too large")
    return data


def verify_apk(apk, analyzer, aapt2):
    manifest = ET.fromstring(tool_output(analyzer, "manifest", "print", str(apk)))
    table = tool_output(aapt2, "dump", "resources", str(apk)).decode("utf-8")
    paths = resolve_paths(manifest, table)
    # Decode the exact entries from this APK, not caller-provided XML or guessed names.
    with ZipFile(apk) as archive:
        entries = archive.namelist()
        for path in paths:
            require(entries.count(path) == 1, "Missing or ambiguous APK entry: " + path)
    rules = [ET.fromstring(tool_output(analyzer, "resources", "xml", "--file", "/" + path, str(apk))) for path in paths]
    verify_rules(*rules)


def main():
    if sys.argv[1:] == ["--apk"]:
        sdk = Path(os.environ["ANDROID_HOME"])
        verify_apk(Path("build/app/outputs/flutter-apk/app-release.apk"),
                   str(sdk / "cmdline-tools/latest/bin/apkanalyzer"),
                   str(sdk / "build-tools/36.0.0/aapt2"))
        return
    require(len(sys.argv) == 1, "Read decoded APK metadata from standard input, not file arguments")
    data = sys.stdin.buffer.read(LIMIT + 1)
    require(len(data) <= LIMIT, "Decoded APK metadata is too large")
    parts = data.split(b"\0")
    require(len(parts) == 4, "Expected manifest, legacy rules, extraction rules and resource table")
    manifest, legacy, extraction = [ET.fromstring(part) for part in parts[:3]]
    paths = resolve_paths(manifest, parts[3].decode("utf-8"))
    # Legacy stdin callers decode canonical paths separately; keep that contract strict.
    require(paths == [f"res/xml/{name}.xml" for _, name in RESOURCES], "Unexpected canonical resource paths")
    verify_rules(legacy, extraction)


if __name__ == "__main__":
    main()
