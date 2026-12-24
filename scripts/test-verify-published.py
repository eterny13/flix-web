#!/usr/bin/env python3
"""Offline guard tests for the cold published-package verifier."""
import argparse
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from contextlib import redirect_stderr, redirect_stdout
import unittest
from unittest.mock import patch
import zipfile

# Importing the verifier should not dirty the checkout with bytecode.
sys.dont_write_bytecode = True
SCRIPT = Path(__file__).with_name("verify-published.py")
spec = importlib.util.spec_from_file_location("verify_published", SCRIPT)
v = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v)
VERSIONS = {"core": "0.9.0", "jdk": "0.7.1"}
MANIFEST = """[package]
version = "0.1.0"
flix = "0.81.0"
[dependencies]
"github:eterny13/flix-web-core" = { version = "0.9.0", mount = "core", security = "plain" }
"github:eterny13/flix-web-jdk" = { version = "0.7.1", mount = "jdk", security = "unrestricted" }
"""
SOURCE = """// optionalInt32QueryParam optionalBoolQueryParam
def main(): Unit \\ IO =
    serveOn("127.0.0.1", 8080, routes())
"""
DOC = f"""# JDK
## Quickstart: your own application
```toml
{MANIFEST}```
```flix
{SOURCE}```
## Other example
```flix
different
```
"""


class PublishedTests(unittest.TestCase):
    def test_versions(self):
        self.assertEqual(v.version_arg("0.9.0"), "0.9.0")
        for bad in ("", "v0.9.0", "0.09.0", "0.9", "0.9.0-rc1", "0.9.0\n1.0.0", "0.9.0;echo x"):
            with self.subTest(bad=bad), self.assertRaises(argparse.ArgumentTypeError):
                v.version_arg(bad)

    def test_cli_rejects_invalid_and_missing_args(self):
        for args in ([], ["0.9.0"], ["0.9.0", "v0.7.1"], ["0.9.0", "0.7.1", "extra"]):
            with self.subTest(args=args):
                result = subprocess.run([sys.executable, str(SCRIPT), *args],
                                        capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("Verify published release", result.stdout)

    def test_metadata_guards(self):
        base = {
            "tag_name": "v0.9.0", "draft": False, "prerelease": False,
            "assets": [{"name": name, "state": "uploaded", "digest": "sha256:" + "a" * 64}
                       for name in ("flix.toml", "package.fpkg")],
        }
        self.assertEqual(len(v.release_digests(base, "0.9.0", "core")), 2)
        for change in (
            {"draft": True}, {"prerelease": True}, {"tag_name": "v0.8.0"}, {"assets": []},
            {"assets": base["assets"] + base["assets"][:1]},
            {"assets": [{**base["assets"][0], "digest": None}, base["assets"][1]]},
            {"assets": [{**base["assets"][0], "state": "new"}, base["assets"][1]]},
        ):
            with self.subTest(change=change), self.assertRaises(v.VerificationError):
                v.release_digests({**base, **change}, "0.9.0", "core")

    def test_extract_exact_tagged_code(self):
        manifest, source = v.extract_quickstart(DOC, VERSIONS)
        self.assertEqual(manifest, MANIFEST)
        self.assertEqual(source, SOURCE)
        self.assertEqual(v.ephemeral_source(source), SOURCE.replace('8080,', '0,'))
        with self.assertRaises(v.VerificationError):
            v.extract_quickstart(DOC, {"core": "0.9.1", "jdk": "0.7.1"})
        with self.assertRaises(v.VerificationError):
            v.extract_quickstart(DOC.replace("security = \"plain\"", "security = \"unrestricted\""), VERSIONS)
        with self.assertRaises(v.VerificationError):
            v.ephemeral_source(source.replace("127.0.0.1", "0.0.0.0"))
        with self.assertRaises(v.VerificationError):
            v.ephemeral_source(source + source)

    def fake_resolved(self, app, extra_core_archive=False, embedded_manifest_mismatch=False):
        lock = ["[lock]", "version = 1", ""]
        metadata = {}
        lock.extend(['[packages."github:eterny13/flix-web-core"."0.7.0"]', 'toml = "sha256:old"', ''])
        if extra_core_archive:
            lock.append('fpkg = "sha256:old"\n')
        for kind, version in VERSIONS.items():
            name = v.package_name(kind)
            base = app / "lib" / "github" / v.OWNER / name / version / f"{name}-{version}"
            base.parent.mkdir(parents=True)
            manifest = f'[package]\nversion = "{version}"\n'.encode()
            manifest_path = Path(str(base) + ".toml")
            manifest_path.write_bytes(manifest)
            archive_path = Path(str(base) + ".fpkg")
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("flix.toml", b"wrong" if embedded_manifest_mismatch else manifest)
            digests = {"flix.toml": v.sha256(manifest_path), "package.fpkg": v.sha256(archive_path)}
            metadata[kind] = digests
            lock.extend([f'[packages."{v.dependency_key(kind)}"."{version}"]',
                         f'toml = "{digests["flix.toml"]}"', f'fpkg = "{digests["package.fpkg"]}"', ""])
        (app / "packages.lock").write_text("\n".join(lock))
        return metadata

    def test_resolution_requires_exact_archives_and_hashes(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            metadata = self.fake_resolved(app)
            v.verify_resolution(app, VERSIONS, metadata, announce=False)
            metadata["core"]["package.fpkg"] = "sha256:wrong"
            with self.assertRaisesRegex(v.VerificationError, "SHA-256 differ"):
                v.verify_resolution(app, VERSIONS, metadata, announce=False)

    def test_lower_bound_manifest_only_allowed_not_archive(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            metadata = self.fake_resolved(app, extra_core_archive=True)
            with self.assertRaisesRegex(v.VerificationError, "resolved archive versions"):
                v.verify_resolution(app, VERSIONS, metadata, announce=False)

    def test_embedded_manifest_must_match(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            metadata = self.fake_resolved(app, embedded_manifest_mismatch=True)
            with self.assertRaisesRegex(v.VerificationError, "embedded archive manifest"):
                v.verify_resolution(app, VERSIONS, metadata, announce=False)

    def test_reap_failed_server(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            # The simulated child starts a new process group, advertises an
            # invalid port and waits. This exercises actual failure cleanup.
            command = [sys.executable, "-c",
                       'import os,time,pathlib; pathlib.Path("pid").write_text(str(os.getpid())); '
                       'print("Listening on port 65536 (Ctrl-C to stop)",flush=True); time.sleep(30)']
            with redirect_stderr(io.StringIO()), self.assertRaisesRegex(v.VerificationError, "invalid port"):
                v.serve_and_check(app, command, os.environ.copy())
            pid = int((app / "pid").read_text())
            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)

    def test_fresh_temp_cleanup_after_failed_compile(self):
        paths = []
        def fake_read_url(url, _accept):
            if "api.github.com" not in url:
                return DOC
            version = url.rsplit("/v", 1)[1]
            return json.dumps({"tag_name": "v" + version, "draft": False, "prerelease": False,
                               "assets": [{"name": name, "state": "uploaded",
                                           "digest": "sha256:" + "a" * 64}
                                          for name in ("flix.toml", "package.fpkg")]})

        def fake_run(command, cwd, _env, timeout=180):
            if command[0] == "sh":
                return "/tmp/compiler.jar"
            if command[-1] == "--version":
                return "The Flix Programming Language 0.81.0"
            paths.append(cwd)
            self.assertFalse((cwd / "packages.lock").exists())
            self.assertFalse((cwd / "lib").exists())
            self.assertEqual((cwd / "src/Main.flix").read_text(), SOURCE)
            raise v.VerificationError("simulated compile failure")

        args = argparse.Namespace(core="0.9.0", jdk="0.7.1", flix_jar="/tmp/compiler.jar")
        with patch.object(v, "read_url", fake_read_url), patch.object(v, "checked_run", fake_run):
            with redirect_stdout(io.StringIO()), self.assertRaisesRegex(v.VerificationError, "simulated compile failure"):
                v.verify(args)
        self.assertEqual(len(paths), 1)
        self.assertFalse(paths[0].exists())


if __name__ == "__main__":
    unittest.main()
