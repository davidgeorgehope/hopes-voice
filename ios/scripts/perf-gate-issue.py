#!/usr/bin/env python3
"""perf-gate-issue.py PENDING.json [--dry-run] : open, or comment on, the open "Speed regression" issue. Needs GH_TOKEN.
PENDING.json is what hv-perfgate-watch.sh writes on a gate FAIL (title, body, range): numbers and commits only."""
import json, os, sys, urllib.request
REPO = "davidgeorgehope/hopes-voice"
p = json.load(open(sys.argv[1])); dry = "--dry-run" in sys.argv
for bad in ("proloquo", "p2g", "marianne", "elinor", "eleanor"):  # public-safe: refuse anything private or third-party
    if bad in p["body"].lower(): sys.exit(f"refusing: body mentions '{bad}'")
def api(method, path, data=None):
    req = urllib.request.Request(f"https://api.github.com/repos/{REPO}{path}", method=method,
        data=json.dumps(data).encode() if data else None,
        headers={"Authorization": f"Bearer {os.environ['GH_TOKEN']}", "Accept": "application/vnd.github+json"})
    return json.load(urllib.request.urlopen(req))
if dry:
    print(f"DRY RUN: would open or comment on '{p['title']}':\n{p['body']}"); sys.exit(0)
open_issues = [i for i in api("GET", "/issues?state=open&per_page=100") if i["title"] == p["title"] and "pull_request" not in i]
if open_issues:
    n = open_issues[0]["number"]; api("POST", f"/issues/{n}/comments", {"body": p["body"]}); print(f"commented on #{n}")
else:
    n = api("POST", "/issues", {"title": p["title"], "body": p["body"]})["number"]; print(f"opened #{n}")
