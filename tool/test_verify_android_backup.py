"""Regression fixtures for the APK backup-policy verifier."""
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name('verify-android-backup.py')
DOMAINS = 'root file database sharedpref external device_root device_file device_database device_sharedpref'.split()
EXCLUSIONS = ''.join(f'<exclude domain="{domain}" path="."/>' for domain in DOMAINS)
TABLE = '''Package name=dev.scanner.qrscanner id=7f
  type xml id=19 entryCount=3
    resource 0x7f190001 xml/scanner_backup_rules
      () (file) res/xml/scanner_backup_rules.xml type=XML
    resource 0x7f190002 xml/scanner_data_extraction_rules
      () (file) res/xml/scanner_data_extraction_rules.xml type=XML
    resource 0x7f190003 xml/other
      () (file) res/xml/other.xml type=XML
'''


class BackupPolicyTest(unittest.TestCase):
    def verify(self, legacy_ref='@ref/0x7f190001', extraction_ref='@ref/0x7f190002',
               table=TABLE, exclusions=EXCLUSIONS, allow_backup='false'):
        manifest = f'''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.scanner.qrscanner">
        <application android:allowBackup="{allow_backup}" android:usesCleartextTraffic="false"
          android:fullBackupContent="{legacy_ref}" android:dataExtractionRules="{extraction_ref}"/>
        </manifest>'''
        legacy = f'<full-backup-content>{exclusions}</full-backup-content>'
        extraction = f'<data-extraction-rules><cloud-backup>{EXCLUSIONS}</cloud-backup><device-transfer>{EXCLUSIONS}</device-transfer></data-extraction-rules>'
        return subprocess.run(
            [sys.executable, str(SCRIPT)],
            input="\0".join([manifest, legacy, extraction, table]),
            capture_output=True, text=True,
        )

    def test_compiled_references(self):
        result = self.verify()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_symbolic_references(self):
        result = self.verify('@xml/scanner_backup_rules', '@xml/scanner_data_extraction_rules')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_wrong_resource_rejected(self):
        self.assertNotEqual(self.verify('@ref/0x7f190003').returncode, 0)

    def test_wrong_resource_path_rejected(self):
        self.assertNotEqual(self.verify(table=TABLE.replace('res/xml/scanner_backup_rules.xml', 'res/xml/other.xml')).returncode, 0)

    def test_alternate_configuration_rejected(self):
        table = TABLE.replace('      () (file) res/xml/scanner_backup_rules.xml type=XML',
                              '      () (file) res/xml/scanner_backup_rules.xml type=XML\n      (v31) (file) res/xml-v31/other.xml type=XML')
        self.assertNotEqual(self.verify(table=table).returncode, 0)

    def test_missing_exclusion_rejected(self):
        self.assertNotEqual(self.verify(exclusions=EXCLUSIONS.replace('<exclude domain="database" path="."/>', '')).returncode, 0)

    def test_path_arguments_rejected(self):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), '../../etc/passwd'],
            input='', capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('not file arguments', result.stderr)

    def test_incomplete_input_rejected(self):
        result = subprocess.run(
            [sys.executable, str(SCRIPT)], input='incomplete',
            capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)

    def test_enabled_backup_rejected(self):
        self.assertNotEqual(self.verify(allow_backup='true').returncode, 0)


if __name__ == '__main__':
    unittest.main()
