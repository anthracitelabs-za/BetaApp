"""Export project-scoped SonarQube Cloud API responses; never export the token."""
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler

HOST = "https://sonarcloud.io"
OUT = Path("sonarcloud-export")
PAGE_SIZE = 100
METRICS = (
    "ncloc,lines,files,directories,classes,functions,statements,complexity,"
    "cognitive_complexity,comment_lines,comment_lines_density,coverage,"
    "line_coverage,branch_coverage,lines_to_cover,uncovered_lines,"
    "conditions_to_cover,uncovered_conditions,duplicated_lines,"
    "duplicated_blocks,duplicated_files,duplicated_lines_density,"
    "bugs,vulnerabilities,code_smells,security_hotspots,security_hotspots_reviewed,"
    "reliability_rating,security_rating,sqale_rating,sqale_index,"
    "new_coverage,new_duplicated_lines_density,new_bugs,new_vulnerabilities,"
    "new_code_smells,new_security_hotspots,new_reliability_rating,"
    "new_security_rating,new_maintainability_rating"
).split(",")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class ApiError(Exception):
    pass


def request(endpoint, params):
    url = HOST + "/api/" + endpoint + "?" + urlencode(params)
    req = Request(url, headers={
        "Authorization": "Bearer " + os.environ["SONAR_TOKEN"],
        "Accept": "application/json",
    })
    opener = build_opener(NoRedirect())
    for attempt in range(4):
        try:
            with opener.open(req, timeout=40) as response:
                return json.load(response)
        except HTTPError as error:
            if error.code not in (429, 500, 502, 503, 504) or attempt == 3:
                raise ApiError("HTTP " + str(error.code)) from None
        except (URLError, TimeoutError, ValueError):
            if attempt == 3:
                raise ApiError("Network or invalid JSON response") from None
        time.sleep(2 ** attempt)


def pages(fetch, endpoint, params, *, limit=None):
    """Keep raw API pages, including auxiliary fields and pagination metadata."""
    result = []
    page = 1
    while True:
        data = fetch(endpoint, dict(params, p=page, ps=PAGE_SIZE))
        result.append(data)
        paging = data.get("paging")
        if not paging:
            raise ApiError("Missing pagination metadata")
        total = int(paging["total"])
        size = int(paging["pageSize"])
        if size <= 0:
            raise ApiError("Invalid page size")
        if page * size >= total:
            return result, True
        if limit is not None and page * size >= limit:
            return result, False
        page += 1


def chunks(values, size=15):
    for start in range(0, len(values), size):
        yield values[start:start + size]


def save(name, value):
    target = OUT / (name + ".json")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n",
                      encoding="utf-8")


def export():
    OUT.mkdir(parents=True, exist_ok=True)
    token = os.environ.get("SONAR_TOKEN", "")
    project = os.environ.get("SONAR_PROJECT_KEY", "")
    branch = os.environ.get("GITHUB_REF_NAME", "")
    manifest = {
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "project": project, "requested_branch": branch,
        "github_sha": os.environ.get("GITHUB_SHA"),
        "scanner_outcome": os.environ.get("SCAN_OUTCOME"),
        "scope": "Project metadata and available analysis data for analysed branches; no raw source or credentials.",
        "reports": {}, "errors": [],
    }

    def collect(name, endpoint, params, paginated=False, limit=None):
        try:
            if paginated:
                data, complete = pages(request, endpoint, params, limit=limit)
                save(name, {"pages": data, "complete": complete})
            else:
                data, complete = request(endpoint, params), True
                save(name, data)
            manifest["reports"][name] = {"complete": complete}
            if not complete:
                manifest["errors"].append({"report": name, "error": "API result limit reached"})
            return data
        except (ApiError, KeyError, TypeError, ValueError) as error:
            message = str(error) if isinstance(error, ApiError) else "Invalid API response shape"
            manifest["reports"][name] = {"complete": False}
            manifest["errors"].append({"report": name, "error": message})
            return None

    if not token or not project:
        manifest["errors"].append({"report": "configuration", "error": "SONAR_TOKEN or SONAR_PROJECT_KEY missing"})
        save("manifest", manifest)
        return 1

    # The task ID is used only against the fixed SonarCloud host.
    report_task = Path(".scannerwork/report-task.txt")
    analysis_id = None
    if report_task.is_file():
        settings = dict(line.split("=", 1) for line in report_task.read_text().splitlines() if "=" in line)
        if settings.get("ceTaskId"):
            task = collect("current-analysis-task", "ce/task", {"id": settings["ceTaskId"]})
            if task:
                analysis_id = task.get("task", {}).get("analysisId")
    manifest["analysis_id"] = analysis_id
    if analysis_id:
        collect("current-analysis-quality-gate", "qualitygates/project_status", {"analysisId": analysis_id})

    collect("project", "components/show", {"component": project})
    branch_data = collect("branches", "project_branches/list", {"project": project})
    collect("pull-requests", "project_pull_requests/list", {"project": project})
    collect("metric-catalogue", "metrics/search", {}, paginated=True)
    branches = branch_data.get("branches", []) if isinstance(branch_data, dict) else []
    names = [b["name"] for b in branches if b.get("name")]
    manifest["analysed_branches"] = names
    manifest["requested_branch_available"] = branch in names
    if branch not in names:
        manifest["errors"].append({"report": "requested-branch", "error": "No analysis for requested branch; other available branches are exported."})
    for index, name in enumerate(names, start=1):
        prefix = "branches/" + str(index).zfill(3) + "/"
        save(prefix + "branch", {"name": name})
        selector = {"branch": name}
        collect(prefix + "quality-gate", "qualitygates/project_status", dict(selector, projectKey=project))
        collect(prefix + "issues", "issues/search", dict(selector, componentKeys=project, additionalFields="_all"), True, 10000)
        hotspots = collect(prefix + "security-hotspots", "hotspots/search", dict(selector, projectKey=project), True)
        if hotspots:
            for page in hotspots:
                for item in page.get("hotspots", []):
                    key = item.get("key")
                    if key and all(c.isalnum() or c in "-_" for c in key):
                        collect(prefix + "hotspot-details/" + key, "hotspots/show", {"hotspot": key})
        collect(prefix + "components", "components/tree", dict(selector, component=project), True)
        collect(prefix + "analysis-history", "project_analyses/search", dict(selector, project=project), True)
        for number, group in enumerate(chunks(METRICS), start=1):
            params = dict(selector, component=project, metricKeys=",".join(group))
            collect(prefix + "project-measures-" + str(number), "measures/component", params)
            collect(prefix + "component-measures-" + str(number), "measures/component_tree", params, True)
        history_metrics = ["ncloc", "coverage", "duplicated_lines_density", "bugs",
                           "vulnerabilities", "code_smells", "complexity", "security_hotspots"]
        collect(prefix + "metric-history", "measures/search_history",
                dict(selector, component=project, metrics=",".join(history_metrics)), True)

    manifest["complete"] = not manifest["errors"]
    save("manifest", manifest)
    print("SonarCloud export: " + str(len(manifest["reports"])) + " reports, "
          + str(len(manifest["errors"])) + " incomplete or unavailable sections.")
    return 0 if manifest["complete"] else 1


if __name__ == "__main__":
    sys.exit(export())
