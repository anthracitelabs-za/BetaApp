"""Regression fixtures for the APK backup-policy verifier."""
import importlib.util
import subprocess
import tempfile
import sys
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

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


spec = importlib.util.spec_from_file_location('backup_verifier', Path(__file__).with_name('verify-android-backup.py'))
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)
MANIFEST = b'<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:allowBackup="false" android:usesCleartextTraffic="false" android:fullBackupContent="@ref/0x7f190001" android:dataExtractionRules="@ref/0x7f190002"/></manifest>'
OPTIMIZED_TABLE = b'''Package name=dev.scanner.qrscanner id=7f
  type xml id=19 entryCount=2
    resource 0x7f190001 xml/scanner_backup_rules
      () (file) res/A1.xml type=XML
    resource 0x7f190002 xml/scanner_data_extraction_rules
      () (file) res/B2.xml type=XML
'''
LEGACY = f'<full-backup-content>{EXCLUSIONS}</full-backup-content>'.encode()
EXTRACTION = f'<data-extraction-rules><cloud-backup>{EXCLUSIONS}</cloud-backup><device-transfer>{EXCLUSIONS}</device-transfer></data-extraction-rules>'.encode()


class OptimizedBackupTest(unittest.TestCase):
    def verify(self, table=OPTIMIZED_TABLE, manifest=MANIFEST, legacy=LEGACY, entries=('res/A1.xml', 'res/B2.xml')):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / 'app.apk'
            with ZipFile(apk, 'w') as archive:
                for entry in entries:
                    archive.writestr(entry, b'fixture')

            def output(*command):
                self.assertEqual(command[-1], str(apk))
                if command[:3] == ('analyzer', 'manifest', 'print'):
                    return manifest
                if command[:3] == ('aapt2', 'dump', 'resources'):
                    return table
                self.assertEqual(command[:4], ('analyzer', 'resources', 'xml', '--file'))
                return {'/res/A1.xml': legacy, '/res/B2.xml': EXTRACTION}[command[4]]

            with patch.object(verifier, 'tool_output', side_effect=output):
                verifier.verify_apk(apk, 'analyzer', 'aapt2')

    def test_optimized_paths_are_decoded(self):
        self.verify()

    def test_missing_entry_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Missing or ambiguous APK entry'):
            self.verify(entries=('res/B2.xml',))

    def test_alias_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Unexpected file or configuration'):
            self.verify(table=OPTIMIZED_TABLE.replace(b'() (file) res/A1.xml type=XML', b'() (reference) 0x7f190002'))

    def test_alternate_configuration_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Unexpected file or configuration'):
            self.verify(table=OPTIMIZED_TABLE.replace(b'() (file) res/A1.xml type=XML', b'() (file) res/A1.xml type=XML\n      (v31) (file) res/C3.xml type=XML'))

    def test_wrong_manifest_id_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Unexpected compiled resource'):
            self.verify(manifest=MANIFEST.replace(b'@ref/0x7f190001', b'@ref/0x7f190002'))

    def test_incomplete_exclusions_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Backup exclusions'):
            self.verify(legacy=LEGACY.replace(b'<exclude domain="database" path="."/>', b''))

    def test_path_traversal_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'Unexpected file or configuration'):
            self.verify(table=OPTIMIZED_TABLE.replace(b'res/A1.xml', b'res/../A1.xml'))

    def test_same_path_rejected(self):
        with self.assertRaisesRegex(SystemExit, 'share a compiled path'):
            self.verify(table=OPTIMIZED_TABLE.replace(b'res/B2.xml', b'res/A1.xml'))


if __name__ == '__main__':
    unittest.main()
