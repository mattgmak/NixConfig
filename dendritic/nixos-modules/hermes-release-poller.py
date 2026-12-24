#!/usr/bin/env python3
"""Poll stable Hermes releases and send signed webhook events."""

import hashlib
import hmac
import json
import os
import ssl
import sys
import tempfile
import urllib.request
from pathlib import Path

REPOSITORY = "NousResearch/hermes-agent"
RELEASES_URL = "https://api.github.com/repos/NousResearch/hermes-agent/releases?per_page=20"
RECEIVER_URL = "http://127.0.0.1:8644/webhooks/github-releases"
STATE_PATH = "/var/lib/hermes-release-poller/state.json"
CA_FILE = "/etc/ssl/certs/ca-certificates.crt"
TIMEOUT = 30
RELEASE_FIELDS = (
    "tag_name",
    "name",
    "html_url",
    "id",
    "published_at",
    "draft",
    "prerelease",
)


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


def load_seen(path):
    if not path.exists():
        return None
    with path.open(encoding="utf-8") as stream:
        state = json.load(stream)
    if not isinstance(state, dict) or not isinstance(state.get("seen_release_ids"), list):
        raise ValueError(f"invalid state file: {path}")
    return {int(release_id) for release_id in state["seen_release_ids"]}


def save_state(path, seen):
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(
        prefix=f".{path.name}.", dir=path.parent
    )
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump({"seen_release_ids": sorted(seen)}, stream)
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


def make_payload(release):
    return {
        "action": "published",
        "repository": {"full_name": REPOSITORY},
        "release": {field: release[field] for field in RELEASE_FIELDS},
    }


def error_message(error, secret=None):
    message = str(error)
    if secret:
        message = message.replace(secret, "<redacted>")
    return message


def deliver(release, receiver_url, secret):
    body = json.dumps(
        make_payload(release), ensure_ascii=False, separators=(",", ":")
    ).encode("utf-8")
    signature = hmac.new(
        secret.encode("utf-8"), body, hashlib.sha256
    ).hexdigest()
    request = urllib.request.Request(
        receiver_url,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "X-GitHub-Event": "release",
            "X-GitHub-Delivery": f"hermes-release-poller-{release['id']}",
            "X-Hub-Signature-256": f"sha256={signature}",
        },
    )
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        status = getattr(response, "status", 200)
        if not 200 <= status < 300:
            raise RuntimeError(f"receiver returned HTTP {status}")
        response.read()


def main():
    state_path = Path(
        os.environ.get("HERMES_RELEASE_POLLER_STATE_PATH", STATE_PATH)
    )
    receiver_url = os.environ.get(
        "HERMES_RELEASE_POLLER_RECEIVER_URL", RECEIVER_URL
    )
    releases_url = os.environ.get(
        "HERMES_RELEASE_POLLER_RELEASES_URL", RELEASES_URL
    )
    ca_file = os.environ.get("HERMES_RELEASE_POLLER_CA_FILE", CA_FILE)
    secret = None
    try:
        releases = stable_releases(fetch_releases(releases_url, ca_file))
        seen = load_seen(state_path)
        if seen is None:
            seen = {state_id(release) for release in releases[:-1]}
            save_state(state_path, seen)
            pending = releases[-1:]
        else:
            pending = [
                release for release in releases if state_id(release) not in seen
            ]
        if pending:
            secret = os.environ.get("WEBHOOK_SECRET")
            if not secret:
                raise RuntimeError("WEBHOOK_SECRET is not set")
            for release in pending:
                try:
                    deliver(release, receiver_url, secret)
                except Exception as error:
                    print(
                        "hermes-release-poller: delivery failed for "
                        f"release {release['id']}: {error_message(error, secret)}",
                        file=sys.stderr,
                    )
                    return 1
                seen.add(state_id(release))
                save_state(state_path, seen)
                print(f"hermes-release-poller: delivered {release['tag_name']}")
        return 0
    except Exception as error:
        print(
            f"hermes-release-poller: {error_message(error, secret)}",
            file=sys.stderr,
        )
        return 1


if __name__ == "__main__":
    sys.exit(main())
