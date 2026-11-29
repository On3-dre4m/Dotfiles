#!/usr/bin/env python3
"""Check Neovim plugin updates (vim.pack lockfile) using the GitHub API.

Exit codes:
    0  success (or --check not given and the lockfile loaded)
    1  lockfile could not be loaded
    2  --check given and at least one plugin could not be checked
    3  --check given and updates are available (no errors)
"""

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from urllib.parse import quote, urlparse

# ============================================================
# Configuration
# ============================================================

GITHUB_API = "https://api.github.com"
TIMEOUT = 15
MAX_WORKERS = 5
WIDTH = 64  # inner width of boxes
GITHUB_HOSTS = ("github.com", "www.github.com")

UPDATE_STATUSES = {
    "NEW RELEASE AVAILABLE",
    "NEW TAG AVAILABLE",
    "NEW COMMITS AVAILABLE",
}


# ============================================================
# ANSI Colors
# ============================================================


class Colors:
    RESET = "\033[0m"
    BOLD = "\033[1m"
    DIM = "\033[2m"

    RED = "\033[31m"
    GREEN = "\033[32m"
    YELLOW = "\033[33m"
    BLUE = "\033[34m"
    CYAN = "\033[36m"
    GRAY = "\033[90m"


USE_COLOR = (
    sys.stdout.isatty()
    and os.getenv("NO_COLOR") is None
    and os.getenv("TERM") != "dumb"
)


def color(text, code):
    if not USE_COLOR:
        return str(text)

    return f"{code}{text}{Colors.RESET}"


def status_label(status):

    labels = {
        "UP TO DATE": ("✓ UP TO DATE", Colors.GREEN),
        "NEW RELEASE AVAILABLE": ("↑ NEW RELEASE", Colors.RED),
        "NEW TAG AVAILABLE": ("↑ NEW TAG", Colors.YELLOW),
        "NEW COMMITS AVAILABLE": ("↑ NEW COMMITS", Colors.YELLOW),
        "AHEAD OF BRANCH": ("» AHEAD OF BRANCH", Colors.BLUE),
        "DIVERGED": ("⑂ DIVERGED", Colors.YELLOW),
        "NO RELEASE": ("○ NO RELEASE", Colors.GRAY),
        "NO TAG": ("○ NO TAG", Colors.GRAY),
        "UNKNOWN": ("? UNKNOWN", Colors.GRAY),
        "ERROR": ("✗ ERROR", Colors.RED),
    }

    label, code = labels.get(status, (status, Colors.GRAY))

    return color(label, code)


# ============================================================
# GitHub API
# ============================================================


class RateLimitError(Exception):
    """Raised when the GitHub API rate limit has been hit."""


def github_request(endpoint):

    token = os.getenv("GITHUB_TOKEN")

    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "nvim-plugin-checker",
        "X-GitHub-Api-Version": "2022-11-28",
    }

    if token:
        headers["Authorization"] = f"Bearer {token}"

    request = urllib.request.Request(f"{GITHUB_API}{endpoint}", headers=headers)

    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            return json.loads(response.read().decode("utf-8"))

    except urllib.error.HTTPError as error:
        remaining = error.headers.get("X-RateLimit-Remaining")

        if error.code == 429 or (error.code == 403 and remaining == "0"):
            reset = error.headers.get("X-RateLimit-Reset")
            hint = ""

            if reset and reset.isdigit():
                when = time.strftime("%H:%M:%S", time.localtime(int(reset)))
                hint = f" (resets at {when})"

            if not token:
                hint += "; set GITHUB_TOKEN to raise the limit"

            raise RateLimitError(f"GitHub API rate limit exceeded{hint}") from error

        raise


# ============================================================
# Repository Helpers
# ============================================================

# scp-like syntax: git@github.com:user/repo.git
SCP_RE = re.compile(r"^(?:[\w.-]+@)?(?P<host>[\w.-]+):(?P<path>(?!//).+)$")


def extract_repo(url):

    if not url:
        raise ValueError("Plugin has no repository URL")

    url = url.strip()

    if "://" in url:
        parsed = urlparse(url)
        host, path = parsed.hostname, parsed.path

    else:
        match = SCP_RE.match(url)

        if not match:
            raise ValueError(f"Invalid repository URL: {url}")

        host, path = match["host"], match["path"]

    if host not in GITHUB_HOSTS:
        raise ValueError(f"Unsupported repository: {url}")

    parts = path.strip("/").removesuffix(".git").split("/")

    if len(parts) < 2 or not parts[0] or not parts[1]:
        raise ValueError(f"Invalid repository URL: {url}")

    return f"{parts[0]}/{parts[1]}"


def clean_version(version):

    if not version:
        return None

    return str(version).strip().strip("'\"") or None


def short_sha(sha):

    if not sha:
        return "Unknown"

    return sha[:12]


def tag_sort_key(tag_name):
    """Sort key for semver-like tags. Returns None for non-version tags."""

    match = re.match(r"^[vV]?(\d+(?:\.\d+)*)(.*)$", tag_name)

    if not match:
        return None

    numbers = [int(n) for n in match.group(1).split(".")]
    numbers += [0] * (8 - len(numbers))

    # A plain version (no -rc1, -beta, ...) outranks its pre-releases.
    is_stable = 1 if not match.group(2) else 0

    return (tuple(numbers[:8]), is_stable)


def pick_latest_tag(tags):
    """Pick the highest version tag; fall back to the first one returned."""

    versioned = [(tag_sort_key(t["name"]), t) for t in tags]
    versioned = [(key, t) for key, t in versioned if key is not None]

    if versioned:
        return max(versioned, key=lambda item: item[0])[1]

    return tags[0]


# ============================================================
# Commit Comparison
# ============================================================


def compare_status(repo, base, head):
    """Relation of `head` to `base`: ahead, behind, identical or diverged.

    Returns None if GitHub cannot compare the two (e.g. unknown commit).
    Rate limit errors propagate to the caller.
    """

    try:
        data = github_request(
            f"/repos/{repo}/compare/{quote(base, safe='')}...{quote(head, safe='')}"
            "?per_page=1"
        )

    except urllib.error.HTTPError as error:
        if error.code in (404, 422):
            return None

        raise

    return data["status"]


def ref_status(repo, current, target, new_label):
    """Status of the locked commit relative to a release/tag commit."""

    if not current:
        return "UNKNOWN"

    if current == target:
        return "UP TO DATE"

    relation = compare_status(repo, current, target)

    if relation == "ahead":
        # Target is newer than the locked commit.
        return new_label

    if relation in ("behind", "identical"):
        # Locked commit is at or past the target.
        return "UP TO DATE"

    if relation == "diverged":
        return "DIVERGED"

    return "UNKNOWN"


def branch_status(repo, current, latest):
    """Status of the locked commit relative to the default branch HEAD."""

    if not current:
        return "UNKNOWN"

    if current == latest:
        return "UP TO DATE"

    relation = compare_status(repo, current, latest)

    if relation == "ahead":
        return "NEW COMMITS AVAILABLE"

    if relation == "identical":
        return "UP TO DATE"

    if relation == "behind":
        # Locked commit is ahead of the default branch.
        return "AHEAD OF BRANCH"

    if relation == "diverged":
        return "DIVERGED"

    return "UNKNOWN"


# ============================================================
# Plugin Lockfile Parser
# ============================================================


def load_plugins(path):

    with open(path, "r", encoding="utf-8") as file:
        data = json.load(file)

    plugins = data.get("plugins") if isinstance(data, dict) else None

    if not isinstance(plugins, dict):
        raise ValueError('Expected a top-level "plugins" object')

    return plugins


def get_plugin_info(plugin):

    return {
        "url": plugin.get("src"),
        "rev": plugin.get("rev"),
        "version": clean_version(plugin.get("version")),
    }


# ============================================================
# Plugin Inspection
# ============================================================


def new_result(name, repository="Unknown"):

    return {
        "name": name,
        "repository": repository,
        "current_version": None,
        "current_rev": None,
        "latest_release": None,
        "latest_release_commit": None,
        "latest_tag": None,
        "latest_tag_commit": None,
        "default_branch": None,
        "latest_commit": None,
        "release_status": "NO RELEASE",
        "tag_status": "NO TAG",
        "branch_status": "UNKNOWN",
        "overall_status": "UNKNOWN",
        "error": None,
    }


def error_result(name, message, repository="Unknown"):

    result = new_result(name, repository)

    result["release_status"] = "ERROR"
    result["tag_status"] = "ERROR"
    result["branch_status"] = "ERROR"
    result["overall_status"] = "ERROR"
    result["error"] = message

    return result


def looks_like_release_pin(version):
    """True if a vim.pack version looks like a tag or version range."""

    return bool(version and re.match(r"^[\s<>=~^vV]*\d", version))


def overall_status(result):
    """The one status that matters for how this plugin is actually tracked."""

    if looks_like_release_pin(result["current_version"]):
        if result["release_status"] != "NO RELEASE":
            return result["release_status"]

        return result["tag_status"]

    return result["branch_status"]


def inspect_plugin(name, plugin):

    info = get_plugin_info(plugin)

    try:
        repo = extract_repo(info["url"])

    except ValueError as error:
        return error_result(name, str(error))

    current_rev = info["rev"]

    result = new_result(name, f"https://github.com/{repo}")
    result["current_version"] = info["version"]
    result["current_rev"] = current_rev

    errors = []

    # Repository metadata
    default_branch = None

    try:
        default_branch = github_request(f"/repos/{repo}")["default_branch"]
        result["default_branch"] = default_branch

    except Exception as error:
        errors.append(f"repository: {error}")

    # Latest published GitHub release
    try:
        release = github_request(f"/repos/{repo}/releases/latest")

        latest_release = release["tag_name"]

        release_commit = github_request(
            f"/repos/{repo}/commits/{quote(latest_release, safe='/')}"
        )["sha"]

        result["latest_release"] = latest_release
        result["latest_release_commit"] = release_commit
        result["release_status"] = ref_status(
            repo, current_rev, release_commit, "NEW RELEASE AVAILABLE"
        )

    except urllib.error.HTTPError as error:
        if error.code != 404:
            result["release_status"] = "ERROR"
            errors.append(f"release: HTTP {error.code} {error.reason}")

    except Exception as error:
        result["release_status"] = "ERROR"
        errors.append(f"release: {error}")

    # Latest Git tag (highest version, not merely the first one returned)
    try:
        tags = github_request(f"/repos/{repo}/tags?per_page=100")

        if tags:
            latest = pick_latest_tag(tags)

            result["latest_tag"] = latest["name"]
            result["latest_tag_commit"] = latest["commit"]["sha"]
            result["tag_status"] = ref_status(
                repo, current_rev, latest["commit"]["sha"], "NEW TAG AVAILABLE"
            )

    except Exception as error:
        result["tag_status"] = "ERROR"
        errors.append(f"tags: {error}")

    # Latest default branch commit
    if default_branch:
        try:
            latest_sha = github_request(
                f"/repos/{repo}/commits/{quote(default_branch, safe='/')}"
            )["sha"]

            result["latest_commit"] = latest_sha
            result["branch_status"] = branch_status(repo, current_rev, latest_sha)

        except Exception as error:
            result["branch_status"] = "ERROR"
            errors.append(f"branch: {error}")

    else:
        result["branch_status"] = "ERROR"

    result["error"] = "; ".join(errors) if errors else None
    result["overall_status"] = overall_status(result)

    return result


# ============================================================
# Terminal Output
# ============================================================


def print_header():

    title = " NEOVIM PLUGIN UPDATE CHECKER "

    print()
    print(color("╭" + "─" * WIDTH + "╮", Colors.CYAN))
    print(
        color("│", Colors.CYAN)
        + color(title.center(WIDTH), Colors.BOLD)
        + color("│", Colors.CYAN)
    )
    print(color("╰" + "─" * WIDTH + "╯", Colors.CYAN))


def print_plugin(result):

    print()
    print(color("━" * (WIDTH + 2), Colors.CYAN))

    print(color("PLUGIN: ", Colors.BOLD) + color(result["name"], Colors.CYAN))

    print(color("REPOSITORY: ", Colors.DIM) + result["repository"])

    print()
    print(color("  CURRENT", Colors.BOLD))

    print(f"  ├── Version : {result['current_version'] or 'Unknown'}")
    print(f"  └── Commit  : {short_sha(result['current_rev'])}")

    print()
    print(color("  REMOTE", Colors.BOLD))

    print(
        f"  ├── Release : "
        f"{result['latest_release'] or 'Not published'}"
        f"  {status_label(result['release_status'])}"
    )

    print(
        f"  ├── Tag     : "
        f"{result['latest_tag'] or 'Not found'}"
        f"  {status_label(result['tag_status'])}"
    )

    print(
        f"  └── Branch  : "
        f"{result['default_branch'] or 'Unknown'}"
        f"  {status_label(result['branch_status'])}"
    )

    print()
    print(color("  LATEST COMMIT: ", Colors.DIM) + short_sha(result["latest_commit"]))

    if result["error"]:
        print(color("  ERROR: ", Colors.RED) + result["error"])


# ============================================================
# Summary
# ============================================================


def print_summary(results):

    total = len(results)

    releases = sum(r["release_status"] == "NEW RELEASE AVAILABLE" for r in results)
    tags = sum(r["tag_status"] == "NEW TAG AVAILABLE" for r in results)
    commits = sum(r["branch_status"] == "NEW COMMITS AVAILABLE" for r in results)

    # Based on how each plugin is actually tracked (release pin vs. branch).
    needs_update = sum(r["overall_status"] in UPDATE_STATUSES for r in results)
    up_to_date = sum(r["overall_status"] == "UP TO DATE" for r in results)

    errors = sum(r["error"] is not None for r in results)

    print()
    print(color("╭" + "─" * WIDTH + "╮", Colors.CYAN))
    print(
        color("│", Colors.CYAN)
        + color(" SUMMARY ".center(WIDTH), Colors.BOLD)
        + color("│", Colors.CYAN)
    )
    print(color("├" + "─" * WIDTH + "┤", Colors.CYAN))

    summary = [
        "Total plugins",
        "Need update",
        "Up to date",
        "New releases (any)",
        "New tags (any)",
        "New commits (any)",
        "Errors",
    ]

    values = [total, needs_update, up_to_date, releases, tags, commits, errors]

    for label, value in zip(summary, values):

        line = f"  {label:<22}: {value}"

        print(color("│", Colors.CYAN) + line.ljust(WIDTH) + color("│", Colors.CYAN))

    print(color("╰" + "─" * WIDTH + "╯", Colors.CYAN))


# ============================================================
# Main
# ============================================================


def main():

    parser = argparse.ArgumentParser(
        description="Check Neovim plugin updates using GitHub API."
    )

    parser.add_argument(
        "lockfile",
        nargs="?",
        default="nvim-pack-lock.json",
        help="Path to Neovim plugin lockfile.",
    )

    parser.add_argument(
        "-j", "--json", dest="json_output", help="Export results to JSON."
    )

    parser.add_argument(
        "-w",
        "--workers",
        type=int,
        default=MAX_WORKERS,
        help="Maximum concurrent workers.",
    )

    parser.add_argument(
        "-c",
        "--check",
        action="store_true",
        help="Exit with 2 on errors, or 3 if updates are available.",
    )

    args = parser.parse_args()

    try:
        plugins = load_plugins(args.lockfile)

    except Exception as error:
        print(f"Cannot load lockfile: {error}", file=sys.stderr)
        return 1

    if not os.getenv("GITHUB_TOKEN"):
        print(
            "Warning: GITHUB_TOKEN is not set. Unauthenticated requests are "
            "limited to 60/hour and each plugin uses about 5-8 requests.",
            file=sys.stderr,
        )

    print_header()

    results = []
    show_progress = sys.stderr.isatty()

    # Concurrent GitHub API requests
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as executor:

        futures = {
            executor.submit(inspect_plugin, name, plugin): name
            for name, plugin in plugins.items()
        }

        for done, future in enumerate(as_completed(futures), start=1):

            name = futures[future]

            try:
                result = future.result()

            except Exception as error:
                result = error_result(name, str(error))

            results.append(result)

            if show_progress:
                print(
                    f"\r[{done}/{len(futures)}] checked {name}".ljust(60),
                    end="",
                    file=sys.stderr,
                    flush=True,
                )

    if show_progress:
        print("\r" + " " * 60 + "\r", end="", file=sys.stderr, flush=True)

    # Restore lockfile ordering, then print in that order
    order = {name: index for index, name in enumerate(plugins)}

    results.sort(key=lambda r: order.get(r["name"], 0))

    for result in results:
        print_plugin(result)

    print_summary(results)

    # JSON export
    if args.json_output:

        with open(args.json_output, "w", encoding="utf-8") as file:

            json.dump(results, file, indent=4)

        print(color(f"\nJSON report saved: {args.json_output}", Colors.GREEN))

    if args.check:

        if any(r["error"] is not None for r in results):
            return 2

        if any(r["overall_status"] in UPDATE_STATUSES for r in results):
            return 3

    return 0


if __name__ == "__main__":
    sys.exit(main())
