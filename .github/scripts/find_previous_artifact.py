#!/usr/bin/env python3
"""Find the newest usable previous Actions artifact for an incremental OTA."""

import json
import os
import sys
import urllib.parse
import urllib.request

PER_PAGE = 100
MAX_PAGES = 10


def api_get(url, token):
    request = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "unica-ci",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def main():
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <artifact-name>", file=sys.stderr)
        return 2

    artifact_name = sys.argv[1]
    repository = os.environ.get("GITHUB_REPOSITORY")
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    current_run = str(os.environ.get("GITHUB_RUN_ID", ""))
    branch = os.environ.get("GITHUB_REF_NAME", "")
    api_url = os.environ.get("GITHUB_API_URL", "https://api.github.com").rstrip("/")

    if not repository or not token:
        raise RuntimeError("GITHUB_REPOSITORY and GH_TOKEN/GITHUB_TOKEN are required")

    candidates = []
    for page in range(1, MAX_PAGES + 1):
        query = urllib.parse.urlencode(
            {"name": artifact_name, "per_page": PER_PAGE, "page": page}
        )
        payload = api_get(
            f"{api_url}/repos/{repository}/actions/artifacts?{query}", token
        )
        artifacts = payload.get("artifacts", [])
        for artifact in artifacts:
            if artifact.get("name") != artifact_name:
                continue
            if artifact.get("expired"):
                continue
            workflow_run = artifact.get("workflow_run") or {}
            if str(workflow_run.get("id", "")) == current_run:
                continue
            if workflow_run.get("head_branch") != branch:
                continue
            candidates.append(artifact)
        if len(artifacts) < PER_PAGE:
            break

    if not candidates:
        return 0

    candidates.sort(key=lambda artifact: artifact.get("created_at", ""), reverse=True)
    print(candidates[0]["id"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
