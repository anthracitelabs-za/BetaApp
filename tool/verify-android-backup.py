"""Check the effective backup policy, using XML decoded from the built APK."""

import re
import sys
import xml.etree.ElementTree as ET

ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_exclusions(element):
    require(element is not None, "Missing backup section")
    require(all(child.tag == "exclude" for child in element), "Unexpected backup inclusion")
    excluded = {
        item.get("domain")
        for item in element
        if item.get("path") in {".", "./"}
    }
    require(excluded == DOMAINS, "Backup exclusions do not cover every domain")


def verify_resource(application, attribute, name, table):
    # apkanalyzer may emit a numeric @ref/0x... instead of a symbolic XML name.
    # Bind the manifest reference to the exact file decoded from this APK, and
    # reject aliases and alternate configurations rather than guessing IDs.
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
    expected = r"\(\)\s+\(file\)\s+res/xml/" + re.escape(name) + r"\.xml(?:\s+type=XML)?"
    require(len(values) == 1 and re.fullmatch(expected, values[0]),
            "Unexpected file or configuration for " + name)
    value = application.get(ANDROID + attribute, "")
    allowed = {"@xml/" + name, "@ref/" + match.group(1), "@" + match.group(1)}
    require(value in allowed, "Unexpected compiled resource for " + attribute + ": " + value)


require(len(sys.argv) == 1, "Read decoded APK metadata from standard input, not file arguments")
limit = 16 * 1024 * 1024
data = sys.stdin.buffer.read(limit + 1)
require(len(data) <= limit, "Decoded APK metadata is too large")
parts = data.split(b"\0")
require(len(parts) == 4, "Expected manifest, legacy rules, extraction rules and resource table")
manifest, legacy, extraction = [ET.fromstring(part) for part in parts[:3]]
table = parts[3].decode("utf-8")
application = manifest.find("application")
require(application is not None, "Missing application")
require(application.get(ANDROID + "allowBackup") == "false", "Backup is enabled")
require(application.get(ANDROID + "usesCleartextTraffic") == "false",
        "Cleartext traffic is enabled")
for attribute, name in (
    ("fullBackupContent", "scanner_backup_rules"),
    ("dataExtractionRules", "scanner_data_extraction_rules"),
):
    verify_resource(application, attribute, name, table)
require(legacy.tag == "full-backup-content", "Wrong legacy backup root")
verify_exclusions(legacy)
require(extraction.tag == "data-extraction-rules", "Wrong extraction root")
verify_exclusions(extraction.find("cloud-backup"))
verify_exclusions(extraction.find("device-transfer"))
print("Verified compiled Android backup and device-transfer exclusions")
