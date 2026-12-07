"""Verify the vendored picker against its recorded published archive and Git blob IDs."""
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1] / "third_party/image_picker_android"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def blob_id(data):
    # Git object identifiers are provenance labels, not the security digest.
    # The published archive is independently pinned by SHA-256 below.
    oid = subprocess.check_output(["git", "hash-object", "--stdin"],
                                  input=data, cwd=ROOT.parents[1]).decode("ascii").strip()
    return "sha1:" + oid


def main():
    record = json.loads((ROOT / "BETAAPP_UPSTREAM.json").read_text())
    prefix = "image_picker_android-v"
    require(record["tag"].startswith(prefix), "Unexpected upstream tag")
    version = record["tag"][len(prefix):]
    url = "https://pub.dev/api/archives/image_picker_android-" + version + ".tar.gz"
    with urllib.request.urlopen(url, timeout=60) as response:
        archive = response.read(32 * 1024 * 1024 + 1)
    require(len(archive) <= 32 * 1024 * 1024, "Archive exceeds limit")
    require(hashlib.sha256(archive).hexdigest() == record["archive_sha256"], "Upstream archive checksum mismatch")
    original = {entry["path"]: entry["git_blob_oid"] for entry in record["original_files"]}
    patched = set(record["patched"])
    require(patched <= original.keys(), "Patch list contains unknown paths")
    local_only = {
        "BETAAPP_UPSTREAM.json", "BETAAPP_PATCH.md", "android/gradle.lockfile",
        "android/src/test/java/io/flutter/plugins/imagepicker/BetaAppBoundedImageTest.java",
    }
    actual = {p.relative_to(ROOT).as_posix() for p in ROOT.rglob("*") if p.is_file() and not any(part in {".dart_tool", "build", ".gradle"} for part in p.relative_to(ROOT).parts)}
    require(original.keys() | local_only <= actual, "Vendor file missing")
    # Check tracked source inventory; generated plugin files are not part of the fork.
    tracked = subprocess.check_output(["git", "ls-files", "-z", "--", str(ROOT)], cwd=ROOT.parents[1]).decode().split("\0")
    tracked_paths = {Path(p).relative_to("third_party/image_picker_android").as_posix() for p in tracked if p}
    require(tracked_paths == original.keys() | local_only, "Unexpected tracked vendor files")
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        members = {m.name.removeprefix("./"): m for m in tar.getmembers() if m.isfile()}
        for path, expected in original.items():
            require(path in members, f"Missing upstream file: {path}")
            source = tar.extractfile(members[path]).read()
            require(blob_id(source) == expected, f"Upstream Git blob mismatch: {path}")
            if path not in patched:
                require((ROOT / path).read_bytes() == source, f"Unexpected local modification: {path}")
    print(f"Verified picker {version}: {len(original)} upstream files and {len(patched)} allowed patches")


if __name__ == "__main__":
    main()
