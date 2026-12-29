#!/usr/bin/env python3
"""Offline unit tests for scripts/check-release-sync.py."""
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).with_name("check-release-sync.py")
spec = importlib.util.spec_from_file_location("check_release_sync", SCRIPT)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def write_valid_repo(root: Path, core_ver="0.11.0", jdk_ver="0.10.0"):
    (root / "packages" / "flix-web-core").mkdir(parents=True)
    (root / "packages" / "flix-web-jdk").mkdir(parents=True)
    (root / ".agents" / "skills" / "demo-skill").mkdir(parents=True)
    (root / "packages" / "flix-web-core" / "flix.toml").write_text(
        f'[package]\nversion = "{core_ver}"\nflix = "0.81.0"\n', encoding="utf-8"
    )
    (root / "packages" / "flix-web-jdk" / "flix.toml").write_text(
        f'[package]\nversion = "{jdk_ver}"\nflix = "0.81.0"\n', encoding="utf-8"
    )
    (root / "packages" / "flix-web-core" / "README.md").write_text(
        "## Usage (from a dependent package)\n\n"
        "```toml\n[dependencies]\n"
        f'"github:eterny13/flix-web-core" = {{ version = "{core_ver}", mount = "core", security = "plain" }}\n'
        "```\n",
        encoding="utf-8",
    )
    (root / "packages" / "flix-web-jdk" / "README.md").write_text(
        "## Quickstart: your own application\n\n"
        "```toml\n[package]\nversion = \"0.1.0\"\nflix = \"0.81.0\"\n\n[dependencies]\n"
        f'"github:eterny13/flix-web-core" = {{ version = "{core_ver}", mount = "core", security = "plain" }}\n'
        f'"github:eterny13/flix-web-jdk" = {{ version = "{jdk_ver}", mount = "jdk", security = "unrestricted" }}\n'
        "```\n\n"
        "```flix\n// optionalInt32QueryParam optionalBoolQueryParam\n"
        "def main(): Unit \\ IO =\n    serveOn(\"127.0.0.1\", 8080, routes())\n```\n",
        encoding="utf-8",
    )
    (root / "README.md").write_text(
        f"https://github.com/eterny13/flix-web-core/releases/tag/v{core_ver}\n"
        f"https://github.com/eterny13/flix-web-jdk/releases/tag/v{jdk_ver}\n"
        f"python3 scripts/verify-published.py {core_ver} {jdk_ver}\n",
        encoding="utf-8",
    )
    (root / "AGENTS.md").write_text("# AGENTS\n", encoding="utf-8")
    (root / "CLAUDE.md").write_text("# CLAUDE\n", encoding="utf-8")
    (root / ".agents" / "skills" / "demo-skill" / "SKILL.md").write_text(
        "---\nname: demo-skill\ndescription: >-\n  Demo skill description.\n---\n\n# Demo\n",
        encoding="utf-8",
    )


class ReleaseSyncTests(unittest.TestCase):
    def test_valid_repo_passes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            self.assertEqual(mod.check_repo(root, verify_root_readme=True), ("0.11.0", "0.10.0"))

    def test_detects_core_readme_drift(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            core_md = root / "packages" / "flix-web-core" / "README.md"
            core_md.write_text(core_md.read_text().replace("0.11.0", "0.10.0"), encoding="utf-8")
            with self.assertRaisesRegex(mod.SyncError, "Core README Usage dependency pin differs"):
                mod.check_repo(root)

    def test_detects_jdk_quickstart_drift(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            jdk_md = root / "packages" / "flix-web-jdk" / "README.md"
            jdk_md.write_text(jdk_md.read_text().replace("0.10.0", "0.9.0"), encoding="utf-8")
            with self.assertRaisesRegex(mod.SyncError, "JDK README Quickstart check failed"):
                mod.check_repo(root)

    def test_detects_skill_name_mismatch_and_missing_description(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            skill = root / ".agents" / "skills" / "demo-skill" / "SKILL.md"
            skill.write_text("---\nname: wrong\ndescription: ok\n---\n", encoding="utf-8")
            with self.assertRaisesRegex(mod.SyncError, "must match folder"):
                mod.check_repo(root)
            skill.write_text("---\nname: demo-skill\ndescription:   \n---\n", encoding="utf-8")
            with self.assertRaisesRegex(mod.SyncError, "description must be non-empty"):
                mod.check_repo(root)

    def test_detects_oversized_agents_md(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            (root / "AGENTS.md").write_text("x" * (mod.AGENTS_MAX_BYTES + 1), encoding="utf-8")
            with self.assertRaisesRegex(mod.SyncError, "exceeds Antigravity rule cap"):
                mod.check_repo(root)

    def test_detects_root_readme_mismatch_when_requested(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_valid_repo(root)
            readme = root / "README.md"
            readme.write_text(readme.read_text().replace("v0.10.0", "v0.9.0"), encoding="utf-8")
            self.assertEqual(mod.check_repo(root, verify_root_readme=False), ("0.11.0", "0.10.0"))
            with self.assertRaisesRegex(mod.SyncError, "missing JDK release link"):
                mod.check_repo(root, verify_root_readme=True)


if __name__ == "__main__":
    unittest.main()
