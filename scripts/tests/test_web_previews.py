"""PR の Web プレビューを Pages に並べる処理を、GitHub に接続せずに確かめる。"""
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('web_previews', ROOT / 'site/web_previews.py')
previews = importlib.util.module_from_spec(spec)
spec.loader.exec_module(previews)

REPO = {'full_name': 'camereon-dev/camereon'}
FORK = {'full_name': 'someone/camereon'}
SHA = 'b' * 40
OLD_SHA = 'a' * 40


def pull(number=12, ref='feat/web', sha=SHA, repo=REPO, title='feat: 画面'):
    return {'number': number, 'title': title, 'head': {'ref': ref, 'sha': sha, 'repo': repo}}


def run(run_id, sha, created, ref='feat/web', repo=REPO, conclusion='success', event='pull_request'):
    return {
        'id': run_id,
        'head_sha': sha,
        'created_at': created,
        'head_branch': ref,
        'head_repository': repo,
        'conclusion': conclusion,
        'event': event,
    }


def archive(files):
    data = io.BytesIO()
    with zipfile.ZipFile(data, 'w') as out:
        for name, content in files.items():
            out.writestr(name, content)
    return data.getvalue()


def built(number=12, sha=SHA):
    return archive({
        'index.html': '<html><head><base href="/"></head></html>',
        'main.dart.js': '',
        'preview.json': json.dumps({'pr': number, 'sha': sha}),
    })


class CandidateRunsTest(unittest.TestCase):
    def test_prefers_the_latest_commit_then_newer_builds(self):
        runs = [
            run(1, OLD_SHA, '2026-12-01T00:00:00Z'),
            run(2, SHA, '2026-12-02T00:00:00Z'),
            run(3, OLD_SHA, '2026-12-03T00:00:00Z'),
        ]
        self.assertEqual([r['id'] for r in previews.candidate_runs(pull(), runs)], [2, 3, 1])

    def test_skips_forks_other_branches_and_unfinished_builds(self):
        runs = [
            run(1, SHA, '2026-12-01T00:00:00Z', repo=FORK),
            run(2, SHA, '2026-12-01T00:00:00Z', ref='other'),
            run(3, SHA, '2026-12-01T00:00:00Z', conclusion='failure'),
            run(4, SHA, '2026-12-01T00:00:00Z', event='push'),
            run(5, SHA, '2026-12-01T00:00:00Z', repo=None),
        ]
        self.assertEqual(previews.candidate_runs(pull(), runs), [])


class OpenPullRequestsTest(unittest.TestCase):
    def test_excludes_forks_and_deleted_head_repositories(self):
        pulls = [pull(1), pull(2, repo=FORK), pull(3, repo=None)]
        with patch.object(previews, 'api', return_value=pulls):
            self.assertEqual([p['number'] for p in previews.open_pull_requests()], [1])


class ArchiveTest(unittest.TestCase):
    def test_rejects_paths_outside_the_preview(self):
        with tempfile.TemporaryDirectory() as directory:
            for name in ('../escape.html', '/absolute.html'):
                with self.assertRaises(ValueError):
                    previews.extract(archive({name: 'x'}), Path(directory))
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_sets_base_href_once(self):
        page = previews.set_base_href('<base href="/"><base href="/">', '/camereon/pr/12/')
        self.assertEqual(page, '<base href="/camereon/pr/12/"><base href="/">')
        with self.assertRaises(ValueError):
            previews.set_base_href('<html></html>', '/camereon/pr/12/')


class AddPreviewTest(unittest.TestCase):
    def add(self, data, found=(run(7, SHA, '2026-12-02T00:00:00Z'), {'id': 1})):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        with patch.object(previews, 'find_artifact', return_value=found), \
                patch.object(previews, 'download', return_value=data):
            return root, previews.add_preview(pull(), root, '/camereon')

    def test_serves_the_build_under_the_pr_path(self):
        root, preview = self.add(built())
        self.assertEqual(preview, {'number': 12, 'title': 'feat: 画面', 'sha': SHA, 'latest': True})
        self.assertIn('<base href="/camereon/pr/12/">', (root / '12' / 'index.html').read_text())

    def test_marks_an_older_commit(self):
        _, preview = self.add(built(sha=OLD_SHA), found=(run(7, OLD_SHA, '2026-12-01T00:00:00Z'), {'id': 1}))
        self.assertFalse(preview['latest'])

    def test_rejects_a_build_for_another_pr(self):
        with self.assertRaises(ValueError):
            self.add(built(number=13))

    def test_skips_prs_without_a_build(self):
        _, preview = self.add(b'', found=None)
        self.assertIsNone(preview)


class IndexPageTest(unittest.TestCase):
    def test_escapes_titles(self):
        page = previews.index_page([{'number': 12, 'title': '<b>x</b>', 'sha': SHA, 'latest': True}])
        self.assertIn('&lt;b&gt;x&lt;/b&gt;', page)
        self.assertIn('href="12/"', page)


if __name__ == '__main__':
    unittest.main()
