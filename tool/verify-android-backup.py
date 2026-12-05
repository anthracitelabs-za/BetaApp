"""Check the effective backup policy, using XML decoded from the built APK."""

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


manifest, legacy, extraction = [ET.parse(path).getroot() for path in sys.argv[1:]]
application = manifest.find("application")
require(application is not None, "Missing application")
require(application.get(ANDROID + "allowBackup") == "false", "Backup is enabled")
require(application.get(ANDROID + "usesCleartextTraffic") == "false",
        "Cleartext traffic is enabled")
for attribute, name in (
    ("fullBackupContent", "scanner_backup_rules"),
    ("dataExtractionRules", "scanner_data_extraction_rules"),
):
    require(application.get(ANDROID + attribute) == "@xml/" + name,
            "Unexpected compiled resource for " + attribute)
require(legacy.tag == "full-backup-content", "Wrong legacy backup root")
verify_exclusions(legacy)
require(extraction.tag == "data-extraction-rules", "Wrong extraction root")
verify_exclusions(extraction.find("cloud-backup"))
verify_exclusions(extraction.find("device-transfer"))
print("Verified compiled Android backup and device-transfer exclusions")
