#!/usr/bin/env python3
"""Cold, read-only verification of the released flix-web quickstart."""
import argparse
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
import zipfile
try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("verify-published.py requires Python 3.11 or later")
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

OWNER = "eterny13"
FLIX_VERSION = "0.81.0"
ROOT = Path(__file__).resolve().parents[1]
ASSETS = {".toml": "flix.toml", ".fpkg": "package.fpkg"}


class VerificationError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise VerificationError(message)


def version_arg(value):
    if not re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", value):
        raise argparse.ArgumentTypeError("expected numeric MAJOR.MINOR.PATCH (without v)")
    return value


def read_url(url, accept):
    request = Request(url, headers={"Accept": accept, "User-Agent": "flix-web-published-verify"})
    try:
        with urlopen(request, timeout=20) as response:
            data = response.read(2 * 1024 * 1024 + 1)
            require(len(data) <= 2 * 1024 * 1024, f"GET {url}: metadata exceeds 2 MiB")
            return data.decode("utf-8")
    except HTTPError as exc:
        raise VerificationError(f"GET {url}: HTTP {exc.code} ({exc.reason})") from exc
    except (URLError, TimeoutError) as exc:
        raise VerificationError(f"GET {url}: {exc}") from exc


def release_digests(record, version, kind):
    require(record.get("tag_name") == "v" + version and
            record.get("draft") is False and record.get("prerelease") is False,
            f"{kind} {version}: expected a public, non-prerelease tag")
    result = {}
    for name in ASSETS.values():
        matches = [a for a in record.get("assets", []) if a.get("name") == name]
        require(len(matches) == 1, f"{kind} {version}: missing or duplicate asset {name}")
        asset = matches[0]
        digest = asset.get("digest")
        require(asset.get("state") == "uploaded" and isinstance(digest, str) and
                re.fullmatch(r"sha256:[0-9a-f]{64}", digest),
                f"{kind} {version}: {name} lacks uploaded SHA-256 metadata")
        result[name] = digest
    return result


def package_name(kind):
    return f"flix-web-{kind}"


def dependency_key(kind):
    return f"github:{OWNER}/{package_name(kind)}"


def extract_quickstart(doc, versions):
    """Extract exactly the tagged TOML/Flix fences, not standalone demo blocks."""
    heading = re.search(r"^## Quickstart: your own application[ \t]*$", doc, re.M)
    require(heading is not None, "tagged JDK README has no Quickstart section")
    section = re.split(r"^## ", doc[heading.end():], maxsplit=1, flags=re.M)[0]

    def block(language):
        matches = re.findall(rf"^```{language}[ \t]*\n(.*?)^```[ \t]*$", section, re.M | re.S)
        require(len(matches) == 1, f"Quickstart must have one fenced {language} block")
        return matches[0]

    manifest, source = block("toml"), block("flix")
    config = tomllib.loads(manifest)
    require(config.get("package", {}).get("flix") == FLIX_VERSION,
            f"Quickstart must target Flix {FLIX_VERSION}; adjust the verifier for a new compiler")
    expected = {
        dependency_key("core"): {"version": versions["core"], "mount": "core", "security": "plain"},
        dependency_key("jdk"): {"version": versions["jdk"], "mount": "jdk", "security": "unrestricted"},
    }
    require(config.get("dependencies") == expected,
            f"Quickstart dependency pins or mounts differ from requested Core {versions['core']} / "
            f"JDK {versions['jdk']}; use the matching tagged quickstart pair")
    require(manifest.endswith("\n") and source.endswith("\n"), "Unexpected missing fence newline")
    return manifest, source


def sha256(path):
    return "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()


def verify_resolution(app, versions, metadata, announce=True):
    """Inspect the resolver's lock entries, not just the requested lower bounds."""
    lock = tomllib.loads((app / "packages.lock").read_text(encoding="utf-8"))
    packages = lock.get("packages", {})
    for kind, version in versions.items():
        entries = packages.get(dependency_key(kind), {})
        # The lower-bound manifest (e.g. core 0.7.0) may also appear in the
        # lock. Only entries carrying an fpkg represent resolved archives.
        resolved = [v for v, entry in entries.items() if "fpkg" in entry]
        require(resolved == [version], f"{kind}: resolved archive versions {resolved}, expected {version}")
        repo = package_name(kind)
        base = app / "lib" / "github" / OWNER / repo / version / f"{repo}-{version}"
        for suffix, name in ASSETS.items():
            path = Path(str(base) + suffix)
            require(path.is_file(), f"{kind} {version}: resolver did not download {name}")
            digest = sha256(path)
            require(digest == metadata[kind][name] == entries[version][suffix[1:]],
                    f"{kind} {version} {name}: release, lock and downloaded SHA-256 differ")
            if announce:
                print(f"OK {kind} {version} {name}: {digest}")
        manifest = Path(str(base) + ".toml").read_bytes()
        with zipfile.ZipFile(Path(str(base) + ".fpkg")) as archive:
            require(archive.namelist().count("flix.toml") == 1 and archive.read("flix.toml") == manifest,
                    f"{kind} {version}: embedded archive manifest differs from published manifest")
        config = tomllib.loads(manifest.decode("utf-8"))
        require(config.get("package", {}).get("version") == version,
                f"{kind}: downloaded manifest declares a different package version")


def ephemeral_source(source):
    require("optionalInt32QueryParam" in source and "optionalBoolQueryParam" in source,
            "Quickstart lacks typed-query routes; adjust verifier for this tagged sample")
    result, count = re.subn(r'serveOn\("127\.0\.0\.1",\s*8080,', 'serveOn("127.0.0.1", 0,', source)
    require(count == 1, "Quickstart must contain one loopback serveOn call on port 8080")
    return result


def checked_run(command, cwd, env, timeout=180):
    try:
        result = subprocess.run(command, cwd=cwd, env=env, check=False,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise VerificationError(f"{command[0]} timed out after {timeout}s") from exc
    require(result.returncode == 0, f"{command[0]} failed ({result.returncode}):\n{result.stdout[-12000:]}")
    return result.stdout


def request(port, method, path):
    # http.client connects directly; no proxy or redirect can leave loopback.
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        connection.request(method, path)
        response = connection.getresponse()
        return response.status, response.read(65536), response.headers
    finally:
        connection.close()


def check_http(port):
    cases = [
        ("GET", "/api/health", 200, "ready"),
        ("GET", "/health", 404, {"error": "Not Found"}),
        ("POST", "/api/health", 405, {"error": "Method Not Allowed"}),
        ("GET", "/api/products", 200, "limit=20; archived=false"),
        ("GET", "/api/products?limit=10&archived=true", 200, "limit=10; archived=true"),
        ("GET", "/api/products?limit=%32%35", 200, "limit=25; archived=false"),
        ("GET", "/api/products?archived=false", 200, "limit=20; archived=false"),
        ("GET", "/api/products?limit=", 400, {"error": "invalid query parameter 'limit': expected an integer"}),
        ("GET", "/api/products?limit=abc", 400, {"error": "invalid query parameter 'limit': expected an integer"}),
        ("GET", "/api/products?limit=2147483648", 400, {"error": "invalid query parameter 'limit': expected an integer"}),
        ("GET", "/api/products?archived=yes", 400, {"error": "invalid query parameter 'archived': expected true or false"}),
        ("HEAD", "/api/health", 200, ""),
    ]
    for method, path, status, expected in cases:
        code, body, headers = request(port, method, path)
        label = f"{method} {path}"
        require(code == status, f"{label}: expected {status}, got {code}: {body!r}")
        if isinstance(expected, dict):
            require(headers.get_content_type() == "application/json", f"{label}: expected JSON content type")
            try:
                decoded = json.loads(body)
            except (ValueError, UnicodeError) as exc:
                raise VerificationError(f"{label}: invalid JSON body {body!r}") from exc
            require(decoded == expected, f"{label}: unexpected JSON body {body!r}")
        else:
            require(body == expected.encode(), f"{label}: unexpected body {body!r}")
        if status == 405:
            require(headers.get("Allow") == "GET, HEAD", f"{label}: incorrect Allow header")
        if method == "HEAD":
            require(headers.get("Content-Length") == "5" and headers.get("Transfer-Encoding") is None,
                    f"{label}: incorrect HEAD framing")
        print(f"OK {label} -> {code}")


def signal_group(pid, sig):
    try:
        os.killpg(pid, sig)
    except ProcessLookupError:
        # The child may exit between poll and signal.
        pass


def serve_and_check(app, command, env):
    log = app / "server.log"
    with log.open("wb") as output:
        server = subprocess.Popen(command, cwd=app, env=env, stdout=output, stderr=subprocess.STDOUT,
                                  start_new_session=True)
        try:
            deadline = time.monotonic() + 120
            port = None
            while time.monotonic() < deadline and server.poll() is None:
                match = re.search(r"^Listening on port ([0-9]+) \(Ctrl-C to stop\)$",
                                  log.read_text(encoding="utf-8", errors="replace"), re.M)
                if match:
                    port = int(match[1])
                    require(0 < port <= 65535, "Server reported an invalid port")
                    try:
                        code, body, _ = request(port, "GET", "/api/health")
                        if code == 200 and body == b"ready":
                            break
                    except (OSError, http.client.HTTPException):
                        pass
                port = None
                time.sleep(1)
            require(port is not None and server.poll() is None, "Tagged server never became ready")
            check_http(port)
        except Exception:
            print(log.read_text(encoding="utf-8", errors="replace")[-12000:], file=sys.stderr)
            raise
        finally:
            # The process group is ours only; clean up on failed checks,
            # timeouts and interruption without touching unrelated servers.
            if server.poll() is None:
                signal_group(server.pid, signal.SIGTERM)
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    signal_group(server.pid, signal.SIGKILL)
                    server.wait()


def verify(args):
    versions = {"core": args.core, "jdk": args.jdk}
    print("=== Verify published release metadata ===", flush=True)
    metadata = {}
    for kind, version in versions.items():
        repo = f"{OWNER}/{package_name(kind)}"
        record = json.loads(read_url(f"https://api.github.com/repos/{repo}/releases/tags/v{version}",
                                     "application/vnd.github+json"))
        metadata[kind] = release_digests(record, version, kind)
    jdk_tag = "v" + versions["jdk"]
    doc = read_url(f"https://raw.githubusercontent.com/{OWNER}/flix-web-jdk/{jdk_tag}/README.md", "text/plain")
    manifest, source = extract_quickstart(doc, versions)
    run_source = ephemeral_source(source)

    env = os.environ.copy()
    # Public checks do not need a private GitHub token or Java options that
    # change the resolver/compiler behavior.
    for key in ("GH_TOKEN", "GITHUB_TOKEN", "GITHUB_PAT", "FLIX_GITHUB_TOKEN",
                "JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS"):
        env.pop(key, None)
    jar = checked_run(["sh", str(ROOT / "scripts/resolve-flix-jar.sh"), args.flix_jar],
                      Path.cwd(), env).splitlines()[-1]
    java = ["java", "-jar", jar]
    version = checked_run(java + ["--version"], Path.cwd(), env, timeout=30).strip()
    require(version == f"The Flix Programming Language {FLIX_VERSION}", f"Unexpected compiler: {version}")
    print(version, flush=True)

    with tempfile.TemporaryDirectory(prefix="flix-web-published-") as work:
        app = Path(work)
        (app / "src").mkdir()
        (app / "flix.toml").write_text(manifest, encoding="utf-8")
        (app / "src/Main.flix").write_text(source, encoding="utf-8")
        require(not (app / "lib").exists() and not (app / "packages.lock").exists(),
                "Consumer directory must be cold")
        print("=== Resolve and compile exact tagged quickstart (empty cache/lock) ===", flush=True)
        print(checked_run(java + ["check"], app, env), end="", flush=True)
        verify_resolution(app, versions, metadata)
        print("=== Real HTTP via published packages (only port changed) ===", flush=True)
        (app / "src/Main.flix").write_text(run_source, encoding="utf-8")
        serve_and_check(app, java + ["run"], env)
        verify_resolution(app, versions, metadata, announce=False)
    print(f"=== PUBLISHED Core {args.core} + JDK {args.jdk}: ALL OK ===")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("core", type=version_arg, help="published core version, e.g. 0.9.0")
    parser.add_argument("jdk", type=version_arg, help="published adapter version, e.g. 0.7.1")
    parser.add_argument("--flix-jar", default=os.environ.get("FLIX_JAR", "/tmp/flix-web-ci/flix.jar"),
                        help=f"Flix {FLIX_VERSION} compiler (or FLIX_JAR)")
    args = parser.parse_args()
    # SIGTERM also unwinds context managers and reaps the server.
    def interrupt(_signum, _frame):
        raise KeyboardInterrupt()
    signal.signal(signal.SIGTERM, interrupt)
    try:
        verify(args)
    except (OSError, ValueError, KeyError, VerificationError, http.client.HTTPException, zipfile.BadZipFile) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("Verification interrupted", file=sys.stderr)
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
