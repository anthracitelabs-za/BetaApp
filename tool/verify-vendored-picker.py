"""Validate the original upstream sources against the pinned Pub archive."""
import hashlib
import io
import json
from pathlib import Path
import tarfile
import urllib.request

root = Path(__file__).resolve().parents[1] / "third_party/image_picker_android"
manifest = json.loads((root / "BETAAPP_UPSTREAM.json").read_text())
url = "https://pub.dev/api/archives/image_picker_android-0.8.13%2B25.tar.gz"
with urllib.request.urlopen(url, timeout=60) as response:
    archive = response.read(32 * 1024 * 1024 + 1)
if len(archive) > 32 * 1024 * 1024:
    raise SystemExit("Unexpected archive size")
if hashlib.sha256(archive).hexdigest() != manifest["archive_sha256"]:
    raise SystemExit("Pinned Pub archive checksum mismatch")

with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
    for name, expected in manifest["original_git_blobs"].items():
        member = tar.extractfile(name)
        if member is None:
            raise SystemExit("Missing original archive file: " + name)
        original = member.read()
        git_hash = hashlib.sha1(
            b"blob " + str(len(original)).encode() + b"\0" + original
        ).hexdigest()
        if git_hash != expected:
            raise SystemExit("Tagged source differs from archive: " + name)
        if name not in manifest["patched"] and (root / name).read_bytes() != original:
            raise SystemExit("Unpatched vendor file differs: " + name)
print("Verified pinned archive and original vendor sources")
