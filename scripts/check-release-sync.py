#!/usr/bin/env python3
"""Offline consistency checks for release manifests, quickstarts, and agent docs."""
import argparse
import importlib.util
from pathlib import Path
import re
import sys

try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("check-release-sync.py requires Python 3.11 or later")

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[1]
SEMVER_RE = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
AGENTS_MAX_BYTES = 24000


class SyncError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise SyncError(message)


def load_verifier(root):
    script = root / "scripts" / "verify-published.py"
    if not script.is_file():
        script = ROOT / "scripts" / "verify-published.py"
    spec = importlib.util.spec_from_file_location("verify_published_sync", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read_manifest(path, expected_flix):
    require(path.is_file(), f"missing manifest: {path}")
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    pkg = data.get("package", {})
    version = pkg.get("version")
    flix = pkg.get("flix")
    require(isinstance(version, str) and SEMVER_RE.fullmatch(version) is not None,
            f"{path}: invalid SemVer package.version {version!r}")
    require(flix == expected_flix, f"{path}: expected flix = {expected_flix!r}, got {flix!r}")
    return version


def check_core_readme(doc, core_version):
    heading = re.search(r"^## Usage \(from a dependent package\)[ \t]*$", doc, re.M)
    require(heading is not None, "packages/flix-web-core/README.md missing Usage section")
    section = re.split(r"^## ", doc[heading.end():], maxsplit=1, flags=re.M)[0]
    blocks = re.findall(r"^```toml[ \t]*\n(.*?)^```[ \t]*$", section, re.M | re.S)
    require(len(blocks) == 1, "Core README Usage section must contain exactly one fenced toml block")
    config = tomllib.loads(blocks[0])
    expected = {
        "github:eterny13/flix-web-core": {
            "version": core_version,
            "mount": "core",
            "security": "plain",
        }
    }
    require(config.get("dependencies") == expected,
            f"Core README Usage dependency pin differs from core {core_version}: {config.get('dependencies')!r}")


def parse_frontmatter(text, path):
    require(text.startswith("---\n"), f"{path}: missing YAML frontmatter")
    end = text.find("\n---\n", 4)
    require(end != -1, f"{path}: unterminated YAML frontmatter")
    raw = text[4:end].splitlines()
    fields = {}
    i = 0
    while i < len(raw):
        line = raw[i]
        if not line.strip() or line.lstrip().startswith("#"):
            i += 1
            continue
        match = re.match(r"^([A-Za-z0-9_-]+):[ \t]*(.*)$", line)
        require(match is not None, f"{path}: malformed frontmatter line {line!r}")
        key, val = match.group(1), match.group(2).strip()
        if val in (">", ">-", "|", "|-"):
            i += 1
            block = []
            while i < len(raw) and (raw[i].startswith(" ") or raw[i].startswith("\t") or not raw[i].strip()):
                block.append(raw[i].strip())
                i += 1
            fields[key] = " ".join(part for part in block if part)
            continue
        fields[key] = val.strip('"').strip("'")
        i += 1
    return fields


def check_agent_docs(root):
    agents = root / "AGENTS.md"
    claude = root / "CLAUDE.md"
    require(agents.is_file(), "missing AGENTS.md at repository root")
    require(claude.is_file(), "missing CLAUDE.md at repository root")
    size = len(agents.read_bytes())
    require(0 < size <= AGENTS_MAX_BYTES,
            f"AGENTS.md size {size} exceeds Antigravity rule cap ({AGENTS_MAX_BYTES} bytes)")
    skills_dir = root / ".agents" / "skills"
    require(skills_dir.is_dir(), "missing .agents/skills directory")
    skill_dirs = sorted(p for p in skills_dir.iterdir() if p.is_dir())
    require(len(skill_dirs) > 0, ".agents/skills contains no skill directories")
    for sdir in skill_dirs:
        skill_md = sdir / "SKILL.md"
        require(skill_md.is_file(), f"missing SKILL.md in {sdir}")
        fm = parse_frontmatter(skill_md.read_text(encoding="utf-8"), skill_md)
        require(fm.get("name") == sdir.name,
                f"{skill_md}: frontmatter name {fm.get('name')!r} must match folder {sdir.name!r}")
        require(bool(fm.get("description", "").strip()),
                f"{skill_md}: frontmatter description must be non-empty")


def check_root_readme(doc, core_version, jdk_version):
    core_tag = f"eterny13/flix-web-core/releases/tag/v{core_version}"
    jdk_tag = f"eterny13/flix-web-jdk/releases/tag/v{jdk_version}"
    verifier_cmd = f"python3 scripts/verify-published.py {core_version} {jdk_version}"
    require(core_tag in doc, f"root README.md missing Core release link for v{core_version}")
    require(jdk_tag in doc, f"root README.md missing JDK release link for v{jdk_version}")
    require(verifier_cmd in doc, f"root README.md missing verifier command '{verifier_cmd}'")


def check_repo(root=ROOT, verify_root_readme=False):
    root = Path(root)
    vp = load_verifier(root)
    core_version = read_manifest(root / "packages" / "flix-web-core" / "flix.toml", vp.FLIX_VERSION)
    jdk_version = read_manifest(root / "packages" / "flix-web-jdk" / "flix.toml", vp.FLIX_VERSION)

    core_readme = root / "packages" / "flix-web-core" / "README.md"
    require(core_readme.is_file(), f"missing {core_readme}")
    check_core_readme(core_readme.read_text(encoding="utf-8"), core_version)

    jdk_readme = root / "packages" / "flix-web-jdk" / "README.md"
    require(jdk_readme.is_file(), f"missing {jdk_readme}")
    try:
        _, source = vp.extract_quickstart(
            jdk_readme.read_text(encoding="utf-8"),
            {"core": core_version, "jdk": jdk_version},
        )
        vp.ephemeral_source(source)
    except vp.VerificationError as exc:
        raise SyncError(f"JDK README Quickstart check failed: {exc}") from exc

    check_agent_docs(root)

    if verify_root_readme:
        readme = root / "README.md"
        require(readme.is_file(), f"missing {readme}")
        check_root_readme(readme.read_text(encoding="utf-8"), core_version, jdk_version)

    return core_version, jdk_version


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=str(ROOT), help="repository root to inspect")
    parser.add_argument("--check-root-readme", action="store_true",
                        help="also require root README.md release links to match flix.toml")
    args = parser.parse_args()
    try:
        core_ver, jdk_ver = check_repo(Path(args.root), verify_root_readme=args.check_root_readme)
    except (OSError, ValueError, SyncError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    suffix = " (including root README.md)" if args.check_root_readme else ""
    print(f"release sync: OK (core {core_ver}, jdk {jdk_ver}){suffix}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
