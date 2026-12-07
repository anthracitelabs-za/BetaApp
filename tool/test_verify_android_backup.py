import unittest
from verify_android_backup import SOURCE, verify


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
