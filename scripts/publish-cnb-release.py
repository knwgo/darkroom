#!/usr/bin/env python3
"""Create/update a CNB Release and upload release assets via CNB OpenAPI.

Uses curl for HTTP transport so it works reliably on both macOS and Linux
runners without extra Python dependencies or SSL cert issues.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
import urllib.parse


API_BASE = "https://api.cnb.cool"
ACCEPT_HEADER = "application/vnd.cnb.api+json"


def curl_request(
    method: str,
    url: str,
    *,
    token: str | None = None,
    json_body: dict | None = None,
    upload_file: str | None = None,
) -> tuple[int, str]:
    with tempfile.NamedTemporaryFile(delete=False) as out_f:
        out_path = out_f.name

    cmd = [
        "curl",
        "-sS",
        "-L",
        "-X",
        method,
        "-o",
        out_path,
        "-w",
        "%{http_code}",
    ]
    if token:
        cmd += [
            "-H",
            f"Accept: {ACCEPT_HEADER}",
            "-H",
            f"Authorization: Bearer {token}",
        ]
    if json_body is not None:
        cmd += [
            "-H",
            "Content-Type: application/json",
            "--data-raw",
            json.dumps(json_body, ensure_ascii=False),
        ]
    if upload_file is not None:
        cmd += [
            "-H",
            "Content-Type: application/octet-stream",
            "--upload-file",
            upload_file,
        ]
    cmd.append(url)

    try:
        res = subprocess.run(cmd, check=True, capture_output=True, text=True)
        status = int(res.stdout.strip())
        with open(out_path, "r", encoding="utf-8", errors="replace") as f:
            body = f.read()
        return status, body
    finally:
        if os.path.exists(out_path):
            os.remove(out_path)


def ensure_release(
    repo: str,
    tag: str,
    name: str,
    body: str,
    target_commitish: str | None,
    token: str,
) -> str:
    quoted_tag = urllib.parse.quote(tag, safe="")
    get_url = f"{API_BASE}/{repo}/-/releases/tags/{quoted_tag}"
    status, resp_body = curl_request("GET", get_url, token=token)
    if status == 200:
        data = json.loads(resp_body)
        release_id = str(data["id"])
        print(f"Found existing CNB release for {tag} (id={release_id})")
        return release_id
    if status != 404:
        raise RuntimeError(f"GET {get_url} failed with HTTP {status}: {resp_body}")

    payload: dict[str, object] = {
        "tag_name": tag,
        "name": name,
        "body": body,
        "draft": False,
        "prerelease": False,
        "make_latest": "true",
    }
    if target_commitish:
        payload["target_commitish"] = target_commitish

    create_url = f"{API_BASE}/{repo}/-/releases"
    status, resp_body = curl_request("POST", create_url, token=token, json_body=payload)
    if status not in (200, 201):
        raise RuntimeError(f"POST {create_url} failed with HTTP {status}: {resp_body}")

    data = json.loads(resp_body)
    release_id = str(data["id"])
    print(f"Created CNB release for {tag} (id={release_id})")
    return release_id


def upload_asset(repo: str, release_id: str, file_path: str, token: str) -> None:
    if not os.path.isfile(file_path):
        raise FileNotFoundError(f"Asset file not found: {file_path}")

    asset_name = os.path.basename(file_path)
    file_size = os.path.getsize(file_path)
    print(f"Uploading {asset_name} ({file_size} bytes) to CNB release {release_id}...")

    req_url = f"{API_BASE}/{repo}/-/releases/{release_id}/asset-upload-url"
    status, resp_body = curl_request(
        "POST",
        req_url,
        token=token,
        json_body={
            "asset_name": asset_name,
            "size": file_size,
            "overwrite": True,
            "ttl": 0,
        },
    )
    if status not in (200, 201):
        raise RuntimeError(f"POST {req_url} failed with HTTP {status}: {resp_body}")

    data = json.loads(resp_body)
    upload_url = data["upload_url"]
    verify_url = data["verify_url"]

    # Step 2: PUT binary directly to presigned URL without Authorization header.
    put_status, put_body = curl_request("PUT", upload_url, upload_file=file_path)
    if put_status not in (200, 201, 204):
        raise RuntimeError(f"PUT upload_url failed with HTTP {put_status}: {put_body}")

    # Step 3: Confirm upload with CNB OpenAPI (ttl=0 => permanent retention).
    if verify_url.startswith("/"):
        verify_url = f"{API_BASE}{verify_url}"
    if "ttl=" not in verify_url:
        sep = "&" if "?" in verify_url else "?"
        verify_url = f"{verify_url}{sep}ttl=0"

    conf_status, conf_body = curl_request("POST", verify_url, token=token)
    if conf_status not in (200, 201, 204):
        raise RuntimeError(f"POST verify_url failed with HTTP {conf_status}: {conf_body}")

    print(f"Uploaded and confirmed {asset_name}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Publish a release and assets to CNB.cool")
    parser.add_argument("--repo", required=True, help="CNB repo slug, e.g. kaynw/darkroom")
    parser.add_argument("--tag", required=True, help="Git tag name, e.g. v0.0.8")
    parser.add_argument("--name", help="Release title (defaults to 'darkroom <tag>')")
    parser.add_argument("--body-file", help="Optional path to markdown release notes file")
    parser.add_argument("--target-commitish", help="Optional commit SHA or branch")
    parser.add_argument("--asset", action="append", default=[], help="Asset file path (repeatable)")
    args = parser.parse_args()

    token = os.environ.get("CNB_TOKEN", "").strip()
    if not token:
        print("CNB_TOKEN is not set; skipping CNB release publish.")
        return 0

    body = ""
    if args.body_file and os.path.isfile(args.body_file):
        with open(args.body_file, "r", encoding="utf-8") as f:
            body = f.read().strip()

    release_name = args.name or f"darkroom {args.tag}"
    release_id = ensure_release(
        repo=args.repo,
        tag=args.tag,
        name=release_name,
        body=body,
        target_commitish=args.target_commitish,
        token=token,
    )

    for asset_path in args.asset:
        upload_asset(args.repo, release_id, asset_path, token)

    print(f"Done: https://cnb.cool/{args.repo}/-/releases/tag/{args.tag}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
