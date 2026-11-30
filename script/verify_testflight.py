# /// script
# requires-python = ">=3.11"
# dependencies = ["PyJWT[crypto]>=2.8,<3"]
# ///
"""Read the distribution state of one macOS build from App Store Connect."""

import argparse
import http.client
import json
import os
from pathlib import Path
import sys
import time
from urllib.parse import urlencode, urlsplit


HOST = "api.appstoreconnect.apple.com"


class Pending(Exception):
    """Apple may have a different answer on the next poll."""


def api_getter():
    import jwt

    key = Path(os.environ["ASC_KEY_PATH"]).expanduser().read_bytes()
    issuer = os.environ["ASC_API_ISSUER_ID"]
    key_id = os.environ["ASC_API_KEY_ID"]

    def get(path, params=None):
        # Pagination supplies an absolute URL. Every request still goes to the fixed API host.
        url = urlsplit(path)
        if url.netloc and (url.netloc != HOST or url.scheme != "https"):
            raise ValueError("Unexpected pagination host")
        if not url.path.startswith("/v1/"):
            raise ValueError("Unexpected API path")
        query = urlencode(params) if params else url.query
        target = url.path + ("?" + query if query else "")
        now = int(time.time())
        token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 120, "aud": "appstoreconnect-v1"},
                           key, algorithm="ES256", headers={"kid": key_id})
        connection = http.client.HTTPSConnection(HOST, timeout=30)
        try:
            connection.request("GET", target, headers={"Authorization": "Bearer " + token})
            response = connection.getresponse()
            if response.status == 429 or 500 <= response.status <= 599:
                raise Pending(f"App Store Connect returned HTTP {response.status}")
            if response.status != 200:
                raise ValueError(f"App Store Connect returned HTTP {response.status} for {url.path}")
            return json.load(response)
        finally:
            connection.close()

    return get


def rows(get, path, params=None):
    while path:
        page = get(path, params)
        yield from page["data"]
        path = page.get("links", {}).get("next")
        params = None


def verify(get, bundle, version, build, group_id, testers):
    apps = list(rows(get, "/v1/apps", {"filter[bundleId]": bundle}))
    if len(apps) != 1:
        raise ValueError("The store bundle identifier must match one accessible app")
    app_id = apps[0]["id"]
    group = next((g for g in rows(get, f"/v1/apps/{app_id}/betaGroups") if g["id"] == group_id), None)
    if group is None:
        raise ValueError("The specified group does not belong to the store app")
    settings = group["attributes"]
    if not settings["isInternalGroup"] or not settings["hasAccessToAllBuilds"]:
        raise ValueError("The group must be internal with automatic build distribution enabled")

    builds = list(rows(get, "/v1/builds", {
        "filter[app]": app_id, "filter[preReleaseVersion.platform]": "MAC_OS",
        "filter[preReleaseVersion.version]": version, "filter[version]": build,
    }))
    if not builds:
        raise Pending("Apple has not listed this macOS build yet")
    if len(builds) != 1:
        raise ValueError("Multiple builds matched the requested macOS version and number")
    record = builds[0]
    attrs = record["attributes"]
    if attrs["expired"]:
        raise ValueError("The build is expired")
    state = attrs["processingState"]
    if state == "PROCESSING":
        raise Pending("Apple is processing the upload")
    if state != "VALID":
        raise ValueError(f"Build processing state is {state}")

    build_id = record["id"]
    detail = get(f"/v1/builds/{build_id}/buildBetaDetail")["data"]["attributes"]["internalBuildState"]
    if detail in {"PROCESSING", "READY_FOR_BETA_TESTING", "IN_EXPORT_COMPLIANCE_REVIEW"}:
        raise Pending(f"Internal testing state is {detail}")
    if detail != "IN_BETA_TESTING":
        raise ValueError(f"Internal testing requires attention: {detail}")
    base = f"/v1/betaGroups/{group_id}"
    if not any(r["id"] == build_id for r in rows(get, base + "/relationships/builds", {"limit": 200})):
        raise Pending("Build is in testing and has not appeared in the group's build list yet")
    if testers:
        members = {r["attributes"]["email"].casefold() for r in rows(get, base + "/betaTesters", {"fields[betaTesters]": "email", "limit": 200})
                   if r["attributes"].get("email")}
        missing = testers - members
        if missing:
            raise ValueError(f"{len(missing)} of {len(testers)} expected testers missing from the group")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle")
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--wait", type=int, default=0, metavar="SECONDS", help="poll while the build is processing")
    args = parser.parse_args()
    if args.wait < 0:
        parser.error("--wait must be nonnegative")
    testers = {part.strip().casefold() for part in os.getenv("ASC_TESTER_EMAILS", "").split(",") if part.strip()}
    deadline = time.monotonic() + args.wait
    try:
        group = os.environ["ASC_BETA_GROUP_ID"]
        get = api_getter()
        while True:
            try:
                verify(get, args.bundle, args.version, args.build, group, testers)
                break
            except (Pending, TimeoutError, ConnectionError, http.client.IncompleteRead) as issue:
                print(f"Waiting: {issue}", file=sys.stderr, flush=True)
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return 3
                time.sleep(min(30, remaining))
    except KeyError as issue:
        print(f"Missing expected setting or API field: {issue}", file=sys.stderr)
        return 1
    except (ValueError, OSError, http.client.HTTPException) as issue:
        print(issue, file=sys.stderr)
        return 1
    print(f"Verified macOS {args.version} ({args.build}) in the automatic internal group.")
    print(f"Matched all {len(testers)} requested testers." if testers else "Tester membership was not requested.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
