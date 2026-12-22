"""開いている PR の Web プレビュー（PR web preview のビルド）を dist/site/pr/ に並べる。"""

import argparse
import html
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import sys
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen
import zipfile


ROOT = Path(__file__).resolve().parent.parent
DESTINATION = ROOT / "dist" / "site" / "pr"
REPOSITORY = "camereon-dev/camereon"
WORKFLOW = "pr-web.yml"
ARTIFACT = "camereon-web-preview"
# Pages の容量（1 GB）に収めるため、更新の新しい PR から数を絞る。1つ約 15 MB。
MAX_PREVIEWS = 20
MAX_ARCHIVE_BYTES = 100 * 1024 * 1024


def _headers(token=True):
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "camereon-pages-build",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if token and os.environ.get("GH_TOKEN"):
        headers["Authorization"] = f"Bearer {os.environ['GH_TOKEN']}"
    return headers


def api(path):
    with urlopen(Request(f"https://api.github.com/{path}", headers=_headers()), timeout=30) as response:
        return json.load(response)


def same_repository(item):
    return bool(item) and item.get("full_name") == REPOSITORY


def open_pull_requests():
    """main 向けで、このリポジトリのブランチから出た PR。フォークのビルドは公開しない。"""
    pulls = api(f"repos/{REPOSITORY}/pulls?state=open&base=main&sort=updated&direction=desc&per_page=100")
    return [pull for pull in pulls if same_repository(pull["head"]["repo"])][:MAX_PREVIEWS]


def candidate_runs(pull, runs):
    """プレビューを探すビルドの順番。PR の最新コミットを先に、なければ新しいものから。"""
    matching = [
        run
        for run in runs
        if run["event"] == "pull_request"
        and run["conclusion"] == "success"
        and same_repository(run["head_repository"])
        and run["head_branch"] == pull["head"]["ref"]
    ]
    return sorted(
        matching,
        key=lambda run: (run["head_sha"] == pull["head"]["sha"], run["created_at"]),
        reverse=True,
    )


def find_artifact(pull):
    branch = quote(pull["head"]["ref"], safe="")
    runs = api(
        f"repos/{REPOSITORY}/actions/workflows/{WORKFLOW}/runs"
        f"?branch={branch}&event=pull_request&status=success&per_page=20"
    )["workflow_runs"]
    for run in candidate_runs(pull, runs):
        artifacts = api(f"repos/{REPOSITORY}/actions/runs/{run['id']}/artifacts?name={ARTIFACT}")["artifacts"]
        for artifact in artifacts:
            if artifact["name"] == ARTIFACT and not artifact["expired"]:
                return run, artifact
    return None


class _KeepRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def download(artifact):
    # 転送先は署名付きの URL なので、GitHub のトークンを渡さないよう自分でたどる
    try:
        build_opener(_KeepRedirect).open(
            Request(artifact["archive_download_url"], headers=_headers()), timeout=30
        )
        raise RuntimeError("Artifact download did not redirect")
    except HTTPError as error:
        if error.code not in (301, 302, 303, 307, 308):
            raise
        location = error.headers["Location"]
    with urlopen(Request(location, headers=_headers(token=False)), timeout=120) as response:
        data = response.read(MAX_ARCHIVE_BYTES + 1)
    if len(data) > MAX_ARCHIVE_BYTES:
        raise ValueError("Preview archive is too large")
    return data


def extract(data, target):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for name in archive.namelist():
            path = PurePosixPath(name)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError(f"Unsafe path in preview archive: {name}")
        archive.extractall(target)


def set_base_href(page, base):
    """Flutter が読み込むファイルの場所を、公開する PR ごとのパスに合わせる。"""
    page, count = re.subn(r'<base href="[^"]*">', f'<base href="{html.escape(base, quote=True)}">', page, count=1)
    if count != 1:
        raise ValueError("No base href in preview index.html")
    return page


def add_preview(pull, root, base_path):
    found = find_artifact(pull)
    if found is None:
        return None
    run, artifact = found
    target = root / str(pull["number"])
    extract(download(artifact), target)
    built = json.loads((target / "preview.json").read_text())
    if built.get("pr") != pull["number"] or built.get("sha") != run["head_sha"]:
        raise ValueError("Preview was built for another PR or commit")
    index = target / "index.html"
    index.write_text(set_base_href(index.read_text(), f"{base_path}/pr/{pull['number']}/"))
    return {
        "number": pull["number"],
        "title": pull["title"],
        "sha": run["head_sha"],
        "latest": run["head_sha"] == pull["head"]["sha"],
    }


def index_page(previews):
    items = "\n".join(
        f'    <li><a href="{p["number"]}/">#{p["number"]} {html.escape(p["title"])}</a>'
        f' <code>{p["sha"][:7]}</code>{"" if p["latest"] else "（最新コミットはビルド中か失敗）"}</li>'
        for p in previews
    )
    body = f"  <ul>\n{items}\n  </ul>" if previews else "  <p>開いている PR のプレビューはありません。</p>"
    return f"""<!DOCTYPE html>
<html lang="ja">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex">
  <title>camereon PR の画面プレビュー</title>
</head>
<body>
  <h1>PR の画面プレビュー</h1>
{body}
</body>
</html>
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-path", default="", help="Pages のパス（例: /camereon）")
    arguments = parser.parse_args()
    shutil.rmtree(DESTINATION, ignore_errors=True)
    DESTINATION.mkdir(parents=True)
    previews = []
    for pull in open_pull_requests():
        try:
            preview = add_preview(pull, DESTINATION, arguments.base_path.rstrip("/"))
        except Exception as error:
            # 1つの PR の失敗で、ほかのプレビューとサイトの公開を止めない
            print(f"PR #{pull['number']}: skipped ({type(error).__name__}: {error})", file=sys.stderr)
            shutil.rmtree(DESTINATION / str(pull["number"]), ignore_errors=True)
            continue
        if preview:
            previews.append(preview)
    (DESTINATION / "index.html").write_text(index_page(previews))
    numbers = ", ".join(f"#{p['number']}" for p in previews)
    print(f"Web previews: {numbers or 'none'}")


if __name__ == "__main__":
    main()
