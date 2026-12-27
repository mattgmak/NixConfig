import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock


POLLER_PATH = Path(__file__).resolve().parents[1] / "hermes-release-poller.py"
SPEC = importlib.util.spec_from_file_location("hermes_release_poller", POLLER_PATH)
poller = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(poller)


class HermesReleasePollerTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.addCleanup(self.tempdir.cleanup)
        root = Path(self.tempdir.name)
        self.repos_file = root / "repos.txt"
        self.state_file = root / "state.json"
        self.env = mock.patch.dict(
            os.environ,
            {
                "HERMES_RELEASE_POLLER_REPOS_FILE": str(self.repos_file),
                "HERMES_RELEASE_POLLER_STATE_PATH": str(self.state_file),
                "HERMES_RELEASE_POLLER_CA_FILE": "/test/ca.pem",
            },
        )
        self.env.start()
        self.addCleanup(self.env.stop)

    def write_repos(self, *lines):
        self.repos_file.write_text("\n".join(lines) + "\n", encoding="utf-8")

    def write_state(self, state):
        self.state_file.write_text(json.dumps(state), encoding="utf-8")

    def read_state(self):
        return json.loads(self.state_file.read_text(encoding="utf-8"))

    @staticmethod
    def release(release_id, tag, published_at, **overrides):
        release = {
            "id": release_id,
            "tag_name": tag,
            "html_url": f"https://github.com/example/repo/releases/tag/{tag}",
            "published_at": published_at,
            "draft": False,
            "prerelease": False,
        }
        release.update(overrides)
        return release

    def run_poller(self, releases_by_repo, handoff_side_effect=None):
        def fetch(url, ca_file):
            self.assertEqual(ca_file, "/test/ca.pem")
            repo = url.split("/repos/", 1)[1].split("/releases?", 1)[0]
            result = releases_by_repo[repo]
            if isinstance(result, Exception):
                raise result
            return result

        with (
            mock.patch.object(poller, "fetch_releases", side_effect=fetch) as fetch_mock,
            mock.patch.object(
                poller, "handoff_release", create=True, side_effect=handoff_side_effect
            ) as handoff_mock,
        ):
            result = poller.main()
        return result, fetch_mock, handoff_mock

    def test_polls_every_listed_repo_and_hands_off_only_newest_fresh_release(self):
        self.write_repos(
            "  # tracked repositories",
            "",
            "opensec-git/Pi-Bolt",
            "   ",
            "NousResearch/hermes-agent",
        )
        releases = {
            "opensec-git/Pi-Bolt": [
                self.release(10, "v1.7.0", "2026-01-01T00:00:00Z"),
                self.release(11, "v1.7.1", "2026-01-02T00:00:00Z"),
            ],
            "NousResearch/hermes-agent": [
                self.release(20, "v1.0.0", "2026-01-01T00:00:00Z"),
                self.release(21, "v1.1.0", "2026-01-02T00:00:00Z"),
            ],
        }

        result, fetch_mock, handoff_mock = self.run_poller(releases)

        self.assertEqual(result, 0)
        self.assertEqual(
            [call.args[0] for call in fetch_mock.call_args_list],
            [
                "https://api.github.com/repos/opensec-git/Pi-Bolt/releases?per_page=20",
                "https://api.github.com/repos/NousResearch/hermes-agent/releases?per_page=20",
            ],
        )
        self.assertEqual(
            [(call.args[0], call.args[1]["tag_name"]) for call in handoff_mock.call_args_list],
            [
                ("opensec-git/Pi-Bolt", "v1.7.1"),
                ("NousResearch/hermes-agent", "v1.1.0"),
            ],
        )
        state = self.read_state()
        self.assertEqual(
            state["repositories"]["opensec-git/Pi-Bolt"]["seen_release_ids"],
            [10, 11],
        )
        self.assertEqual(
            state["repositories"]["NousResearch/hermes-agent"]["seen_release_ids"],
            [20, 21],
        )

    def test_newest_unseen_stable_only_and_marks_all_fetched_stable_ids(self):
        repo = "example/repo"
        self.write_repos(repo)
        self.write_state(
            {"repositories": {repo: {"seen_release_ids": [1]}}}
        )
        releases = [
            self.release(1, "v1.0.0", "2026-01-01T00:00:00Z"),
            self.release(2, "v1.1.0", "2026-01-02T00:00:00Z"),
            self.release(3, "v1.2.0", "2026-01-03T00:00:00Z"),
            self.release(4, "draft", "2026-01-04T00:00:00Z", draft=True),
            self.release(5, "prerelease", "2026-01-05T00:00:00Z", prerelease=True),
        ]

        result, _, handoff_mock = self.run_poller({repo: releases})

        self.assertEqual(result, 0)
        handoff_mock.assert_called_once()
        self.assertEqual(handoff_mock.call_args.args[1]["id"], 3)
        self.assertEqual(
            self.read_state()["repositories"][repo]["seen_release_ids"],
            [1, 2, 3],
        )

        result, _, handoff_mock = self.run_poller({repo: releases})
        self.assertEqual(result, 0)
        handoff_mock.assert_not_called()

    def test_legacy_state_migrates_without_resending_seen_hermes_releases(self):
        repo = "NousResearch/hermes-agent"
        self.write_repos(repo)
        self.write_state({"seen_release_ids": [1, 2]})
        releases = [
            self.release(1, "v1.0.0", "2026-01-01T00:00:00Z"),
            self.release(2, "v1.1.0", "2026-01-02T00:00:00Z"),
        ]

        result, _, handoff_mock = self.run_poller({repo: releases})

        self.assertEqual(result, 0)
        handoff_mock.assert_not_called()
        self.assertEqual(
            self.read_state(),
            {"repositories": {repo: {"seen_release_ids": [1, 2]}}},
        )

    def test_legacy_state_keeps_seen_ids_when_new_release_is_handed_off(self):
        repo = "NousResearch/hermes-agent"
        self.write_repos(repo)
        self.write_state({"seen_release_ids": [1]})
        releases = [
            self.release(1, "v1.0.0", "2026-01-01T00:00:00Z"),
            self.release(2, "v1.1.0", "2026-01-02T00:00:00Z"),
        ]

        result, _, handoff_mock = self.run_poller({repo: releases})

        self.assertEqual(result, 0)
        handoff_mock.assert_called_once()
        self.assertEqual(handoff_mock.call_args.args[1]["id"], 2)
        self.assertEqual(
            self.read_state()["repositories"][repo]["seen_release_ids"],
            [1, 2],
        )

    def test_failed_handoff_continues_and_leaves_repo_unseen_for_retry(self):
        bad_repo = "example/bad"
        good_repo = "example/good"
        self.write_repos(bad_repo, good_repo)
        self.write_state(
            {"repositories": {bad_repo: {"seen_release_ids": [1]}}}
        )
        releases = {
            bad_repo: [
                self.release(1, "v1.0.0", "2026-01-01T00:00:00Z"),
                self.release(2, "v1.1.0", "2026-01-02T00:00:00Z"),
            ],
            good_repo: [
                self.release(10, "v2.0.0", "2026-01-01T00:00:00Z"),
                self.release(11, "v2.1.0", "2026-01-02T00:00:00Z"),
            ],
        }

        def fail_bad(repo, release):
            if repo == bad_repo:
                raise RuntimeError("handoff failed")

        result, _, handoff_mock = self.run_poller(releases, fail_bad)

        self.assertEqual(result, 1)
        self.assertEqual(
            [call.args[0] for call in handoff_mock.call_args_list],
            [bad_repo, good_repo],
        )
        state = self.read_state()
        self.assertEqual(
            state["repositories"][bad_repo]["seen_release_ids"], [1]
        )
        self.assertEqual(
            state["repositories"][good_repo]["seen_release_ids"], [10, 11]
        )

        result, _, handoff_mock = self.run_poller(releases)
        self.assertEqual(result, 0)
        handoff_mock.assert_called_once()
        self.assertEqual(handoff_mock.call_args.args[0], bad_repo)
        self.assertEqual(handoff_mock.call_args.args[1]["id"], 2)
        self.assertEqual(
            self.read_state()["repositories"][bad_repo]["seen_release_ids"],
            [1, 2],
        )

    def test_fetch_failure_and_empty_release_list_do_not_stop_other_repos(self):
        failed_repo = "example/failed"
        empty_repo = "example/empty"
        good_repo = "example/good"
        self.write_repos(failed_repo, empty_repo, good_repo)
        releases = {
            failed_repo: RuntimeError("fetch failed"),
            empty_repo: [],
            good_repo: [self.release(1, "v1.0.0", "2026-01-01T00:00:00Z")],
        }

        result, fetch_mock, handoff_mock = self.run_poller(releases)

        self.assertEqual(result, 1)
        self.assertEqual(fetch_mock.call_count, 3)
        handoff_mock.assert_called_once()
        self.assertEqual(handoff_mock.call_args.args[0], good_repo)
        state = self.read_state()
        self.assertNotIn(failed_repo, state["repositories"])
        self.assertNotIn(empty_repo, state["repositories"])
        self.assertEqual(
            state["repositories"][good_repo]["seen_release_ids"], [1]
        )

    def test_handoff_uses_exact_resume_command_environment_and_prompt(self):
        repo = "opensec-git/Pi-Bolt"
        release = self.release(
            11,
            "v1.7.1",
            "2026-01-02T00:00:00Z",
            html_url="https://github.com/opensec-git/Pi-Bolt/releases/tag/v1.7.1",
        )
        expected_prompt = (
            "New stable GitHub release for opensec-git/Pi-Bolt: v1.7.1 "
            "(https://github.com/opensec-git/Pi-Bolt/releases/tag/v1.7.1). "
            "Invoke the version-bump skill for this release only. Check current pins, "
            "create or reuse the consolidated version-bump worktree as the skill directs, "
            "assess and verify the update, and leave deployment, push, and switch to owner "
            "approval. Do not expose or invent credentials."
        )

        with mock.patch.object(poller, "subprocess", create=True) as subprocess_mock:
            poller.handoff_release(repo, release)

        subprocess_mock.run.assert_called_once()
        args, kwargs = subprocess_mock.run.call_args
        self.assertEqual(
            args[0],
            [
                "/run/current-system/sw/bin/hermes",
                "chat",
                "--query-file",
                "-",
                "--resume",
                "local-61f7012cf02c61e4177fdde983dc81b513bfd8437219251b30193726512ba494",
                "--in",
                "/home/agent/NixConfig",
            ],
        )
        self.assertNotIn("-t", args[0])
        self.assertNotIn("-s", args[0])
        self.assertEqual(kwargs["input"], expected_prompt)
        self.assertEqual(kwargs["env"]["HERMES_HOME"], "/home/agent/hermes/.hermes")
        self.assertTrue(kwargs["check"])


if __name__ == "__main__":
    unittest.main()
