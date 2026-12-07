import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from verify_android_backup import SOURCE, verify, verify_apk


class BackupPolicyTest(unittest.TestCase):
    def setUp(self):
        self.manifest = (SOURCE / "AndroidManifest.xml").read_text()
        self.legacy = (SOURCE / "res/xml/scanner_backup_rules.xml").read_text()
        self.modern = (SOURCE / "res/xml/scanner_data_extraction_rules.xml").read_text()

    def test_current_policy(self):
        verify(self.manifest, self.legacy, self.modern)

    def test_reject_enabled_backup(self):
        with self.assertRaises(ValueError):
            verify(self.manifest.replace('allowBackup="false"', 'allowBackup="true"'), self.legacy, self.modern)

    def test_reject_cleartext_traffic(self):
        with self.assertRaisesRegex(ValueError, "cleartext"):
            verify(self.manifest.replace('usesCleartextTraffic="false"', 'usesCleartextTraffic="true"'), self.legacy, self.modern)

    def test_reject_non_apk_without_running_tools(self):
        with tempfile.TemporaryDirectory() as directory, \
             patch.dict(os.environ, {"ANDROID_HOME": directory}), \
             patch("verify_android_backup.subprocess.check_output", return_value="") as execute:
            path = Path(directory) / "sample.txt"
            path.touch()
            with self.assertRaisesRegex(ValueError, "APK file"):
                verify_apk(path)
            execute.assert_not_called()

    def test_reject_compiled_resource_traversal(self):
        resources = "resource 0x7f010001 xml/scanner_backup_rules\n  (file) res/../outside.xml\n"
        with tempfile.TemporaryDirectory() as directory, \
             patch.dict(os.environ, {"ANDROID_HOME": directory}), \
             patch("verify_android_backup.subprocess.check_output", return_value=resources) as execute:
            apk = Path(directory) / "sample.apk"
            apk.touch()
            with self.assertRaisesRegex(ValueError, "Missing compiled resource path"):
                verify_apk(apk)
            execute.assert_called_once()

    def test_debug_policy(self):
        debug = (SOURCE.parent / "debug/AndroidManifest.xml").read_text()
        verify(debug, self.legacy, self.modern)

    def test_reject_missing_database_exclusion(self):
        with self.assertRaises(ValueError):
            verify(self.manifest, self.legacy.replace('<exclude domain="database" path="." />', ""), self.modern)

    def test_reject_missing_transfer_policy(self):
        with self.assertRaises(ValueError):
            verify(self.manifest, self.legacy, self.modern.replace("device-transfer", "unknown-transfer"))

    def test_reject_unbound_policy(self):
        with self.assertRaises(ValueError):
            verify(self.manifest.replace("@xml/scanner_backup_rules", "@xml/other"), self.legacy, self.modern)


if __name__ == "__main__":
    unittest.main()
