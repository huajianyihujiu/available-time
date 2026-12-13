#!/usr/bin/env python3
import argparse
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "mingyi-lab/available-time"
BUNDLE = "com.lishangrong.availabletime"
LICENSE_FILES = ("LICENSE", "THIRD_PARTY_NOTICES.md")
LOCAL = {".build", ".swiftpm", "dist", "evidence", ".git", "__pycache__"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def git(*args):
    return subprocess.check_output(["git", "-C", ROOT, *args]).decode().rstrip("\n")


def allowed(path):
    p = PurePosixPath(path)
    parts = [s.lower() for s in p.parts]
    return (bool(parts) and not p.is_absolute() and ".." not in parts
            and not any(s in LOCAL or s.endswith(".app") or s.startswith(".env") for s in parts)
            and p.name.lower() not in {"auth.json", "credentials", "id_rsa", "id_ed25519", ".ds_store"}
            and (p.suffix.lower() not in {".key", ".p12", ".pem", ".mobileprovision", ".plist"}
                 or path == "Resources/Info.plist"))


def lint(root=ROOT):
    for folder, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in LOCAL]
        for name in files:
            path = Path(folder) / name
            rel = path.relative_to(root).as_posix()
            if name.lower() in {"agents.md", "agents.override.md", "skill.md", "claude.md"} or name.endswith(".rules"):
                require(rel == "AGENTS.md" and not path.is_symlink() and path.stat().st_size <= 175,
                        f"Unmeasured agent context: {rel}")
                text = path.read_text()
                for target in re.findall(r"(?:[.]+/)*[.]agents/[A-Za-z0-9_./-]+[.]md", text):
                    ref = (root / target).resolve()
                    require(root.resolve() in ref.parents and ref.is_file(),
                            f"Instruction references an unavailable project file: {target}")
    for unit in (root / "SourcesNative").glob("*.[mh]"):
        require(not re.search(r'\b(?:NSURLSession|NSURLConnection|SMAppService|SMLoginItemSetEnabled|CGEventKeyboardGetUnicodeString|CGEventGetIntegerValueField)\b',unit.read_text()),
                f"Review new network, login or raw event access: {unit.name}")
    return identity(root)


def identity(root):
    with (root / "Resources/Info.plist").open("rb") as f:
        meta = plistlib.load(f)
    require(meta.get("CFBundleIdentifier") == BUNDLE and meta.get("CFBundleExecutable") == "AvailableTime"
            and meta.get("LSUIElement") is True, "Unexpected application identity")
    for name in LICENSE_FILES:
        require((root / name).stat().st_size > 0, f"Empty {name}")
    return meta


def package(app):
    meta = identity(ROOT)
    contents = app / "Contents"
    with (contents / "Info.plist").open("rb") as f:
        require(plistlib.load(f) == meta, "Wrong Info.plist")
    for name in LICENSE_FILES:
        require((ROOT / name).read_bytes() == (contents / "Resources" / name).read_bytes(),
                f"Missing or modified {name}")
    executable = contents / "MacOS" / meta["CFBundleExecutable"]
    require(os.access(executable, os.X_OK), "Executable missing")

    def uuids(path):
        return [line.split()[1] for line in subprocess.check_output(
            ["xcrun", "dwarfdump", "--uuid", path], text=True).splitlines() if line.startswith("UUID:")]

    ids = uuids(executable)
    require(ids and ids == uuids(ROOT / ".build/native/AvailableTime"), "Unexpected Mach-O UUID")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)


def lease(previous, tree, files, expected):
    require(set(files) == set(expected) and files and len(files) == len(expected), "Unexpected staged paths")
    require(all(allowed(p) for p in files), "Local-only files in index")
    require(previous == git("rev-parse", "HEAD") and tree != git("rev-parse", "HEAD^{tree}"), "Stale or empty update")
    return dict(repository_full_name=REPOSITORY, branch_name="main", expected_sha=previous, force=False)


def stage(remote, paths):
    require(git("rev-parse", "--show-toplevel") == str(ROOT), "Not the application repository")
    require(git("symbolic-ref", "--short", "HEAD") == "main", "Not on main")
    require(git("remote", "get-url", "origin") == f"https://github.com/{REPOSITORY}.git", "Unexpected origin")
    tree = git("write-tree")
    changed = git("diff", "--cached", "--no-renames", "--name-only", "-z", "HEAD").split("\0")[:-1]
    request = lease(remote, tree, changed, paths)
    git("diff", "--cached", "--check", "HEAD")
    for p in changed:
        entry = git("ls-tree", tree, "--", p)
        if not entry:
            continue
        require(entry.startswith(("100644 blob ", "100755 blob ")), f"Unsupported object: {p}")
        raw = subprocess.check_output(["git", "-C", ROOT, "show", f"{tree}:{p}"])
        require(not re.search(rb"-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----|(?:ghp_|github_pat_|sk-proj-)[A-Za-z0-9_-]{20,}", raw),
                f"Possible credential in {p}")
    with tempfile.TemporaryDirectory() as d:
        git("checkout-index", "--all", "--prefix=" + d + "/")
        for command in (["./script/test.sh"], ["./script/build_and_run.sh", "--build"]):
            subprocess.run(command, check=True, cwd=d, stdout=sys.stderr)
    require(tree == git("write-tree") and remote == git("rev-parse", "HEAD"),
            "Index or HEAD changed during verification")
    return dict(tree=tree, paths=changed, update_ref=request)


def verify(remote, tree, previous):
    require(git("rev-parse", "HEAD") == git("rev-parse", "origin/main") == remote, "Commit mismatch")
    require(git("rev-parse", "HEAD^{tree}") == tree and git("show", "-s", "--format=%P", "HEAD") == previous,
            "Tree or parent mismatch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    modes = parser.add_subparsers(dest="mode", required=True)
    modes.add_parser("lint")
    modes.add_parser("package").add_argument("app", type=Path)
    before = modes.add_parser("stage")
    before.add_argument("remote_head")
    before.add_argument("paths", nargs="+")
    after = modes.add_parser("verify")
    for name in ["remote_head", "remote_tree", "previous"]:
        after.add_argument(name)
    args = parser.parse_args()
    try:
        if args.mode == "lint":
            lint()
        elif args.mode == "package":
            package(args.app)
        elif args.mode == "stage":
            print(json.dumps(stage(args.remote_head, args.paths), ensure_ascii=False))
        else:
            verify(args.remote_head, args.remote_tree, args.previous)
    except (ValueError, OSError, subprocess.CalledProcessError) as e:
        parser.error(str(e))
