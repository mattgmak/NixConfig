#!/usr/bin/env python3
"""Poll tracked GitHub releases and hand new stable releases to Hermes."""

import json
import os
import ssl
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

REPOSITORY = "NousResearch/hermes-agent"
REPOS_FILE = "/home/agent/hermes/.hermes/github-release-repos.txt"
STATE_PATH = "/var/lib/hermes-release-poller/state.json"
HERMES_HOME = "/home/agent/hermes/.hermes"
HERMES_BIN = os.environ.get(
    "HERMES_RELEASE_POLLER_HERMES_BIN", "/run/current-system/sw/bin/hermes"
)
SESSION_ID = "local-61f7012cf02c61e4177fdde983dc81b513bfd8437219251b30193726512ba494"
WORKDIR = "/home/agent/NixConfig"
CA_FILE = "/etc/ssl/certs/ca-certificates.crt"
TIMEOUT = 30


def fetch_releases(url, ca_file):
    request = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "hermes-release-poller",
        },
    )
    if url.startswith("https:"):
        context = ssl.create_default_context(cafile=ca_file)
        response = urllib.request.urlopen(request, timeout=TIMEOUT, context=context)
    else:
        response = urllib.request.urlopen(request, timeout=TIMEOUT)
    with response:
        releases = json.loads(response.read())
    if not isinstance(releases, list):
        raise ValueError("GitHub releases response is not a list")
    return releases


def releases_url(repo):
    return f"https://api.github.com/repos/{repo}/releases?per_page=20"


def read_repositories(path):
    repositories = []
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            repo = line.split("#", 1)[0].strip()
            if repo:
                repositories.append(repo)
    return repositories


def state_id(release):
    return int(release["id"])


def stable_releases(releases):
    stable = (
        release
        for release in releases
        if not release.get("draft", False) and not release.get("prerelease", False)
    )
    return sorted(
        stable,
        key=lambda release: (release.get("published_at") or "", state_id(release)),
    )


def _release_ids(value, path):
    if isinstance(value, dict):
        value = value.get("seen_release_ids")
    if not isinstance(value, list):
        raise ValueError(f"invalid state file: {path}")
    return {int(release_id) for release_id in value}


def load_state(path):
    if not path.exists():
        return {}, False
    with path.open(encoding="utf-8") as stream:
        state = json.load(stream)
    if not isinstance(state, dict):
        raise ValueError(f"invalid state file: {path}")
    if "seen_release_ids" in state:
        return {REPOSITORY: _release_ids(state["seen_release_ids"], path)}, True
    repositories = state.get("repositories")
    if not isinstance(repositories, dict):
        raise ValueError(f"invalid state file: {path}")
    return {
        repo: _release_ids(repo_state, path)
        for repo, repo_state in repositories.items()
    }, False


def save_state(path, seen_by_repo):
    state = {
        "repositories": {
            repo: {"seen_release_ids": sorted(seen)}
            for repo, seen in sorted(seen_by_repo.items())
        }
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(
        prefix=f".{path.name}.", dir=path.parent
    )
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump(state, stream, sort_keys=True)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary_name, path)
    except BaseException:
        try:
            os.unlink(temporary_name)
        except FileNotFoundError:
            pass
        raise


def release_prompt(repo, release):
    return (
        f"New stable GitHub release for {repo}: {release['tag_name']} "
        f"({release['html_url']}). Invoke the version-bump skill for this release only. "
        "Check current pins, create or reuse the consolidated version-bump worktree as the skill directs, "
        "assess and verify the update, and leave deployment, push, and switch to owner approval. "
        "Do not expose or invent credentials."
    )


def handoff_release(repo, release):
    environment = os.environ.copy()
    environment["HERMES_HOME"] = HERMES_HOME
    subprocess.run(
        [
            HERMES_BIN,
            "chat",
            "--query-file",
            "-",
            "--resume",
            SESSION_ID,
            "--in",
            WORKDIR,
        ],
        input=release_prompt(repo, release),
        text=True,
        env=environment,
        check=True,
    )


def main():
    state_path = Path(
        os.environ.get("HERMES_RELEASE_POLLER_STATE_PATH", STATE_PATH)
    )
    repos_path = Path(
        os.environ.get("HERMES_RELEASE_POLLER_REPOS_FILE", REPOS_FILE)
    )
    ca_file = os.environ.get("HERMES_RELEASE_POLLER_CA_FILE", CA_FILE)
    try:
        repositories = read_repositories(repos_path)
        seen_by_repo, legacy_state = load_state(state_path)
    except Exception as error:
        print(f"hermes-release-poller: {error}", file=sys.stderr)
        return 1

    failed = False
    for repo in repositories:
        try:
            releases = stable_releases(
                fetch_releases(releases_url(repo), ca_file)
            )
            seen = seen_by_repo.get(repo, set())
            pending = [
                release for release in releases if state_id(release) not in seen
            ]
        except Exception as error:
            failed = True
            print(
                f"hermes-release-poller: fetch failed for {repo}: {error}",
                file=sys.stderr,
            )
            continue

        if not pending:
            if legacy_state and repo == REPOSITORY:
                try:
                    save_state(state_path, seen_by_repo)
                except Exception as error:
                    failed = True
                    print(
                        f"hermes-release-poller: state migration failed for {repo}: {error}",
                        file=sys.stderr,
                    )
                else:
                    legacy_state = False
            continue

        newest = pending[-1]
        try:
            handoff_release(repo, newest)
        except Exception as error:
            failed = True
            print(
                f"hermes-release-poller: handoff failed for {repo} "
                f"release {newest['id']}: {error}",
                file=sys.stderr,
            )
            continue

        updated_state = {
            repo_name: set(release_ids)
            for repo_name, release_ids in seen_by_repo.items()
        }
        updated_state[repo] = seen | {state_id(release) for release in releases}
        try:
            save_state(state_path, updated_state)
        except Exception as error:
            failed = True
            print(
                f"hermes-release-poller: state save failed for {repo}: {error}",
                file=sys.stderr,
            )
            continue
        seen_by_repo = updated_state
        legacy_state = False
        print(f"hermes-release-poller: handed off {repo} {newest['tag_name']}")

    if legacy_state and not failed:
        try:
            save_state(state_path, seen_by_repo)
        except Exception as error:
            failed = True
            print(
                f"hermes-release-poller: state migration failed: {error}",
                file=sys.stderr,
            )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
