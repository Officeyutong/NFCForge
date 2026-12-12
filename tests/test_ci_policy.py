#!/usr/bin/env python3
"""Unit tests for ci/version_policy.py and scripts/sync_version.py."""

from pathlib import Path
import importlib.util
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def load_module(name: str, rel_path: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / rel_path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def git(repo: Path, *args):
    return subprocess.run(
        ["git", "-C", str(repo), *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def main():
    vp = load_module("version_policy", "ci/version_policy.py")
    with tempfile.TemporaryDirectory(prefix="nfcforge-ci-test-") as td:
        repo = Path(td)
        git(repo, "init", "-b", "main")
        git(repo, "config", "user.name", "ci-test")
        git(repo, "config", "user.email", "ci-test@example.com")
        (repo / "VERSION").write_text("1.0.0\n")
        git(repo, "add", "VERSION")
        git(repo, "commit", "-m", "init")
        sha1 = git(repo, "rev-parse", "HEAD")

        # 1. Initial push on default branch -> should release
        r = vp.policy(repo, {"before": "0" * 40, "repository": {"default_branch": "main"}}, "push", "refs/heads/main")
        assert r["should_release"] is True and r["version"] == "1.0.0", r

        # 2. Same VERSION on next commit -> should NOT release
        (repo / "README.md").write_text("hello\n")
        git(repo, "add", "README.md")
        git(repo, "commit", "-m", "docs")
        sha2 = git(repo, "rev-parse", "HEAD")
        r = vp.policy(repo, {"before": sha1, "repository": {"default_branch": "main"}}, "push", "refs/heads/main")
        assert r["should_release"] is False and r["previous_version"] == "1.0.0", r

        # 3. Changed VERSION on default branch -> should release
        (repo / "VERSION").write_text("1.0.1\n")
        git(repo, "add", "VERSION")
        git(repo, "commit", "-m", "bump 1.0.1")
        r = vp.policy(repo, {"before": sha2, "repository": {"default_branch": "main"}}, "push", "refs/heads/main")
        assert r["should_release"] is True and r["version"] == "1.0.1" and r["previous_version"] == "1.0.0", r

        # 4. Feature branch push even with changed VERSION -> should NOT release
        r = vp.policy(repo, {"before": sha2, "repository": {"default_branch": "main"}}, "push", "refs/heads/feat")
        assert r["should_release"] is False, r

        # 5. Manual workflow_dispatch -> should NOT release
        r = vp.policy(repo, {"before": sha2, "repository": {"default_branch": "main"}}, "workflow_dispatch", "refs/heads/main")
        assert r["should_release"] is False, r

    print("ALL CI version_policy tests PASSED")


if __name__ == "__main__":
    main()
