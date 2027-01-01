#!/usr/bin/env python3
# Docs:
#   The DORA metrics    https://dora.dev/guides/dora-metrics-four-keys/
#   Pipelines (GitLab)  https://docs.gitlab.com/api/pipelines/
#   Jobs (GitLab)       https://docs.gitlab.com/api/jobs/
#   Releases (GitLab)   https://docs.gitlab.com/api/releases/
#   Bulk (Elastic)      https://www.elastic.co/docs/api/doc/elasticsearch/operation/operation-bulk
"""Measures how MicroCRM is delivered, with the four DORA metrics.

They answer two questions. Do we deliver quickly?
  deployment frequency   new versions per day
  lead time              time between the merge of a version and its arrival
Do we break things?
  change failure rate    share of the versions that did not work once online
  time to restore        time needed to make the application work again

Everything is measured on staging, the last step of our pipeline: there is no
production yet. Only new versions count. Deploying the same version twice
changes nothing for a visitor.

Usage:
  scripts/dora.py            shows the metrics
  scripts/dora.py --kibana   writes the requests to paste in Kibana (Dev Tools)

It only reads GitLab and needs no token, because the project is public.
"""

import json
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from statistics import median

GITLAB_PROJECT = "https://gitlab.com/api/v4/projects/younesyousfipro-group%2Forion%2Fmicrocrm"
ELASTIC_INDEX = "dora-microcrm"

# Day of the first deployment to staging. Older pipelines are skipped: GitLab
# only accepts a limited number of requests without a token.
FIRST_DEPLOYMENT = "2026-12-30"


# ---------------------------------------------------------------------------
# 1. Small helpers
# ---------------------------------------------------------------------------

def read_gitlab(path):
    """Reads a whole list from GitLab, which sends 100 items per page."""
    items = []
    page = "1"
    while page:
        separator = "&" if "?" in path else "?"
        url = f"{GITLAB_PROJECT}/{path}{separator}per_page=100&page={page}"
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                items += json.load(response)
                page = response.headers.get("x-next-page")  # empty on the last page
        except urllib.error.HTTPError as error:
            if error.code == 429:
                seconds = int(error.headers.get("retry-after", 3600))
                sys.exit(f"GitLab received too many requests: try again in {seconds // 60} minutes.")
            sys.exit(f"GitLab refused the request (error {error.code}): {url}")
    return items


def to_date(text):
    # Python before 3.11 does not understand the "Z" that GitLab writes for UTC
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def minutes_between(start, end):
    return round((end - start).total_seconds() / 60, 1)


# ---------------------------------------------------------------------------
# 2. Read the history of staging in GitLab
# ---------------------------------------------------------------------------

def version_at(date, releases):
    """The version a pipeline deploys: the latest one merged at that date."""
    merged = [r for r in releases if to_date(r["commit"]["created_at"]) <= date]
    if not merged:
        return None
    return max(merged, key=lambda r: to_date(r["commit"]["created_at"]))


def read_staging_history():
    """Returns the new versions put on staging and the smoke tests run there."""
    releases = read_gitlab("releases")
    deployments = {}   # version -> its first deployment
    smoke_tests = []

    for pipeline in read_gitlab("pipelines?ref=main&order_by=id&sort=asc"):
        if pipeline["created_at"] < FIRST_DEPLOYMENT:
            continue
        # include_retried: a red test stays in the history once it is run again
        jobs = read_gitlab(f"pipelines/{pipeline['id']}/jobs?include_retried=true")
        finished = [j for j in jobs if j["status"] in ("success", "failed")]

        for job in finished:
            if job["name"] not in ("deploy-staging", "smoke-staging"):
                continue
            release = version_at(to_date(job["commit"]["created_at"]), releases)
            if release is None:
                continue
            version = release["tag_name"]
            end = to_date(job["finished_at"])

            if job["name"] == "smoke-staging":
                smoke_tests.append({"version": version, "end": end, "status": job["status"]})

            # A failed deployment is not counted: Helm put the previous version back
            if job["name"] == "deploy-staging" and job["status"] == "success":
                known = deployments.get(version)
                if known is None or end < known["deployed"]:
                    deployments[version] = {
                        "version": version,
                        "merged": to_date(release["commit"]["created_at"]),
                        "deployed": end,
                    }

    smoke_tests.sort(key=lambda test: test["end"])
    return sorted(deployments.values(), key=lambda d: d["deployed"]), smoke_tests


# ---------------------------------------------------------------------------
# 3. Measure each version
# ---------------------------------------------------------------------------

def measure(deployment, smoke_tests):
    """Adds the lead time, the result of the smoke test and the repair time."""
    own_tests = [t for t in smoke_tests if t["version"] == deployment["version"]]
    failures = [t for t in own_tests if t["status"] == "failed"]

    if failures:
        result = "failed"
    elif own_tests:
        result = "passed"
    else:
        result = "not run"

    # Repaired at the next green smoke test, whatever the version that fixed it
    minutes_to_restore = None
    if failures:
        broken = failures[0]["end"]
        repairs = [t["end"] for t in smoke_tests if t["status"] == "success" and t["end"] > broken]
        if repairs:
            minutes_to_restore = minutes_between(broken, repairs[0])

    return {
        **deployment,
        "lead_time_minutes": minutes_between(deployment["merged"], deployment["deployed"]),
        "smoke_test": result,
        "minutes_to_restore": minutes_to_restore,
    }


# ---------------------------------------------------------------------------
# 4. Show the result
# ---------------------------------------------------------------------------

def print_metrics(versions):
    first_day = versions[0]["deployed"].date()
    today = datetime.now(timezone.utc).date()
    days = (today - first_day).days + 1

    failed = [v for v in versions if v["smoke_test"] == "failed"]
    repairs = [v["minutes_to_restore"] for v in failed if v["minutes_to_restore"] is not None]
    lead_time = median(v["lead_time_minutes"] for v in versions)

    print(f"MicroCRM on staging, from {first_day} to {today} ({days} days, UTC)\n")
    print(f"{'Version':<10}{'Deployed (UTC)':<20}{'Lead time':<12}Smoke test")
    for v in versions:
        lead = f"{v['lead_time_minutes']} min"
        print(f"{v['version']:<10}{v['deployed']:%Y-%m-%d %H:%M}    {lead:<12}{v['smoke_test']}")

    print()
    print(f"Deployment frequency   {len(versions) / days:.1f} per day ({len(versions)} versions)")
    print(f"Lead time (median)     {lead_time:.1f} min")
    print(f"Change failure rate    {100 * len(failed) / len(versions):.0f} % ({len(failed)} of {len(versions)})")
    if repairs:
        print(f"Time to restore        {median(repairs):.1f} min (median)")
    else:
        print("Time to restore        no value: nothing to repair")


def print_kibana_requests(versions):
    """One document per version. The index is emptied then filled again, so
    these requests can be pasted as often as needed without any duplicate."""
    fields = {
        "@timestamp": {"type": "date"},           # end of the deployment
        "merged_at": {"type": "date"},
        "version": {"type": "keyword"},
        "smoke_test": {"type": "keyword"},
        "lead_time_minutes": {"type": "double"},
        "minutes_to_restore": {"type": "double"},  # declared, or Kibana rejects it while empty
    }
    print(f"DELETE {ELASTIC_INDEX}?ignore_unavailable=true\n")
    print(f"PUT {ELASTIC_INDEX}")
    print(json.dumps({"mappings": {"properties": fields}}, indent=2))
    print(f"\nPOST {ELASTIC_INDEX}/_bulk?refresh=true")
    for v in versions:
        print(json.dumps({"index": {"_id": v["version"]}}))
        print(json.dumps({
            "@timestamp": v["deployed"].isoformat(),
            "merged_at": v["merged"].isoformat(),
            "version": v["version"],
            "smoke_test": v["smoke_test"],
            "lead_time_minutes": v["lead_time_minutes"],
            "minutes_to_restore": v["minutes_to_restore"],
        }))


def main():
    options = sys.argv[1:]
    if options not in ([], ["--kibana"]):
        sys.exit("Usage: scripts/dora.py [--kibana]")

    deployments, smoke_tests = read_staging_history()
    if not deployments:
        sys.exit("No version was deployed to staging yet.")
    versions = [measure(d, smoke_tests) for d in deployments]

    if options == ["--kibana"]:
        print_kibana_requests(versions)
    else:
        print_metrics(versions)


if __name__ == "__main__":
    main()
