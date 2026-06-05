#!/usr/bin/env python3

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import ssl
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Callable


ROOT = Path(__file__).resolve().parents[2]
ARTIFACTS = ROOT / "artifacts"
MC_VERSION = os.environ.get("MC_VERSION", "1.21.1")

UA = "minecraft-stack-artifact-fetcher/3.0"
CHUNK_SIZE = 1024 * 1024
PROGRESS_INTERVAL_SECONDS = 2.0
RETRYABLE_HTTP = {408, 425, 429, 500, 502, 503, 504}

SERVERS = ["velocity", "lobby", "survival", "mirror", "creative", "featured"]
SERVER_ORDER = {server: index for index, server in enumerate(SERVERS)}
CATEGORY_ORDER = {"server": 0, "mods": 1, "plugins": 2}

DEFAULT_FABRIC_MODS = [
    "fabric-api",
    "carpet",
    "carpet-extra",
    "fabricproxy-lite",
    "syncmatica",
    "servux",
    "creeper-no-break-blocks",
]
DEFAULT_CREATIVE_MODS = [
    "fabric-api",
    "fabricproxy-lite",
    "syncmatica",
    "servux",
    "worldedit",
]
DEFAULT_LOBBY_PLUGINS = [
    "luckperms",
    "minimotd",
]
DEFAULT_VELOCITY_PLUGINS: list[str] = []

PRINT_LOCK = threading.Lock()
JSON_CACHE: dict[str, object] = {}
JSON_CACHE_LOCK = threading.Lock()
PAPER_CACHE: dict[tuple[str, str | None], tuple[str, int, str]] = {}
PAPER_CACHE_LOCK = threading.Lock()
FABRIC_CACHE: tuple[str, str, str] | None = None
FABRIC_CACHE_LOCK = threading.Lock()


@dataclass
class DownloadTask:
    server: str
    category: str
    name: str
    version: str
    url: str
    dest: Path
    group: str | None = None
    size: int | None = None
    index: int = 0
    total: int = 0

    @property
    def label(self) -> str:
        if self.version:
            return f"{self.server} {self.category}: {self.name} {self.version}"
        return f"{self.server} {self.category}: {self.name}"


@dataclass
class ResolveJob:
    server: str
    category: str
    name: str
    fn: Callable[[], list[DownloadTask]]

    @property
    def label(self) -> str:
        return f"{self.server}/{self.category}/{self.name}"


@dataclass(frozen=True)
class GitHubReleaseSpec:
    owner: str
    repo: str
    tag: str
    asset: str | None = None


@dataclass
class ResolveResult:
    job: ResolveJob
    tasks: list[DownloadTask]
    status: str
    message: str = ""
    elapsed: float = 0.0


@dataclass
class DownloadResult:
    task: DownloadTask
    status: str
    bytes_written: int = 0
    message: str = ""


def emit(message: str, *, stderr: bool = False) -> None:
    with PRINT_LOCK:
        print(message, file=sys.stderr if stderr else sys.stdout, flush=True)


def log(message: str) -> None:
    emit(message)


def warn(message: str) -> None:
    emit(f"warning: {message}", stderr=True)


def env_int(name: str, default: int) -> int:
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    try:
        return max(1, int(raw))
    except ValueError:
        warn(f"{name}={raw!r} is not an integer; using {default}")
        return default


def relative(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def format_bytes(value: int | None) -> str:
    if value is None:
        return "unknown"
    amount = float(value)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if amount < 1024 or unit == "GiB":
            if unit == "B":
                return f"{int(amount)} {unit}"
            return f"{amount:.1f} {unit}"
        amount /= 1024
    return f"{amount:.1f} GiB"


def format_duration(seconds: float) -> str:
    if seconds < 60:
        return f"{seconds:.1f}s"
    minutes = int(seconds // 60)
    rest = int(seconds % 60)
    return f"{minutes}m{rest:02d}s"


def progress_bar(done: int, total: int | None, width: int = 18) -> str:
    if not total or total <= 0:
        return "[" + ("." * width) + "]"
    ratio = min(1.0, max(0.0, done / total))
    filled = int(width * ratio)
    return "[" + ("#" * filled) + ("." * (width - filled)) + f"] {ratio * 100:5.1f}%"


def retry_delay(attempt: int) -> float:
    return min(2 ** (attempt - 1), 10)


def should_retry_http(exc: urllib.error.HTTPError) -> bool:
    return exc.code in RETRYABLE_HTTP


def request_bytes(url: str, *, timeout: int, retries: int) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(1, retries + 1):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as response:
                return response.read()
        except urllib.error.HTTPError as exc:
            if attempt >= retries or not should_retry_http(exc):
                raise
            delay = retry_delay(attempt)
            warn(f"metadata retry {attempt}/{retries}: HTTP {exc.code} {url}; waiting {delay:.0f}s")
            time.sleep(delay)
        except (urllib.error.URLError, TimeoutError, ssl.SSLError) as exc:
            if attempt >= retries:
                raise
            delay = retry_delay(attempt)
            warn(f"metadata retry {attempt}/{retries}: {url}: {exc}; waiting {delay:.0f}s")
            time.sleep(delay)
    raise RuntimeError(f"metadata request failed after {retries} attempts: {url}")


def get_json(url: str, *, timeout: int, retries: int):
    with JSON_CACHE_LOCK:
        if url in JSON_CACHE:
            return JSON_CACHE[url]

    data = json.loads(request_bytes(url, timeout=timeout, retries=retries).decode("utf-8"))

    with JSON_CACHE_LOCK:
        JSON_CACHE[url] = data

    return data


def head_size(url: str, *, timeout: int) -> int | None:
    req = urllib.request.Request(url, headers={"User-Agent": UA}, method="HEAD")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            raw = response.headers.get("Content-Length")
            return int(raw) if raw else None
    except urllib.error.HTTPError as exc:
        if exc.code not in {403, 404, 405}:
            warn(f"size check failed: HTTP {exc.code} {url}")
        return None
    except (urllib.error.URLError, TimeoutError, ssl.SSLError) as exc:
        warn(f"size check skipped: {url}: {exc}")
        return None


def split_projects(value: str) -> list[str]:
    projects: list[str] = []
    for item in value.replace("\n", ",").split(","):
        project = item.strip()
        if project:
            projects.append(project)
    return projects


def read_project_file(path: Path) -> list[str]:
    if not path.exists():
        return []

    projects: list[str] = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if line:
            projects.append(line)
    return projects


def split_modrinth_entry(entry: str) -> tuple[str, str | None]:
    slug, separator, version_selector = entry.partition("@")
    slug = slug.strip()
    version_selector = version_selector.strip()

    if not slug:
        raise RuntimeError(f"empty Modrinth project entry: {entry!r}")
    if separator and not version_selector:
        raise RuntimeError(f"missing Modrinth version selector: {entry!r}")

    return slug, version_selector or None


def configured_projects(server: str, kind: str, fallback: list[str]) -> list[str]:
    env_name = f"{server.upper()}_MODRINTH_PROJECTS"
    env_value = os.environ.get(env_name)
    if env_value is not None:
        return split_projects(env_value)

    projects = read_project_file(ROOT / "servers" / server / f"{kind}.txt")
    return projects or list(fallback)


def latest_papermc_build(
    project: str,
    version: str | None,
    *,
    timeout: int,
    retries: int,
) -> tuple[str, int, str]:
    cache_key = (project, version)
    with PAPER_CACHE_LOCK:
        cached = PAPER_CACHE.get(cache_key)
    if cached:
        return cached

    project_data = get_json(f"https://api.papermc.io/v2/projects/{project}", timeout=timeout, retries=retries)
    versions = project_data["versions"]

    resolved_version = version
    if resolved_version is None:
        stable = [item for item in versions if "SNAPSHOT" not in item]
        resolved_version = (stable or versions)[-1]

    version_data = get_json(
        f"https://api.papermc.io/v2/projects/{project}/versions/{resolved_version}",
        timeout=timeout,
        retries=retries,
    )
    build = version_data["builds"][-1]

    build_data = get_json(
        f"https://api.papermc.io/v2/projects/{project}/versions/{resolved_version}/builds/{build}",
        timeout=timeout,
        retries=retries,
    )
    filename = build_data["downloads"]["application"]["name"]
    result = (resolved_version, build, filename)

    with PAPER_CACHE_LOCK:
        PAPER_CACHE[cache_key] = result

    return result


def paper_server_task(
    server: str,
    project: str,
    dest: Path,
    version: str | None,
    *,
    timeout: int,
    retries: int,
) -> DownloadTask:
    resolved_version, build, filename = latest_papermc_build(
        project,
        version,
        timeout=timeout,
        retries=retries,
    )
    url = (
        f"https://api.papermc.io/v2/projects/{project}/versions/{resolved_version}"
        f"/builds/{build}/downloads/{filename}"
    )
    return DownloadTask(
        server=server,
        category="server",
        name=project,
        version=f"{resolved_version} build {build}",
        url=url,
        dest=dest,
    )


def latest_fabric_server(
    *,
    timeout: int,
    retries: int,
) -> tuple[str, str, str]:
    global FABRIC_CACHE

    with FABRIC_CACHE_LOCK:
        if FABRIC_CACHE is not None:
            return FABRIC_CACHE

    loaders = get_json(
        f"https://meta.fabricmc.net/v2/versions/loader/{MC_VERSION}",
        timeout=timeout,
        retries=retries,
    )
    loader = next((item["loader"]["version"] for item in loaders if item["loader"].get("stable")), None)
    if loader is None:
        loader = loaders[0]["loader"]["version"]

    installers = get_json("https://meta.fabricmc.net/v2/versions/installer", timeout=timeout, retries=retries)
    installer = next((item["version"] for item in installers if item.get("stable")), None)
    if installer is None:
        installer = installers[0]["version"]

    url = f"https://meta.fabricmc.net/v2/versions/loader/{MC_VERSION}/{loader}/{installer}/server/jar"
    result = (url, loader, installer)

    with FABRIC_CACHE_LOCK:
        FABRIC_CACHE = result

    return result


def fabric_server_task(
    server: str,
    *,
    timeout: int,
    retries: int,
) -> DownloadTask:
    url, loader, installer = latest_fabric_server(timeout=timeout, retries=retries)
    return DownloadTask(
        server=server,
        category="server",
        name="fabric",
        version=f"loader {loader} installer {installer}",
        url=url,
        dest=ARTIFACTS / server / "server.jar",
    )


def modrinth_versions(slug: str, loaders: list[str], game_version: str, *, timeout: int, retries: int):
    params = urllib.parse.urlencode(
        {
            "loaders": json.dumps(loaders),
            "game_versions": json.dumps([game_version]),
        }
    )
    return get_json(
        f"https://api.modrinth.com/v2/project/{slug}/version?{params}",
        timeout=timeout,
        retries=retries,
    )


def modrinth_version_by_id(version_id: str, *, timeout: int, retries: int):
    try:
        return get_json(f"https://api.modrinth.com/v2/version/{version_id}", timeout=timeout, retries=retries)
    except urllib.error.HTTPError as exc:
        if exc.code in {400, 404}:
            return None
        raise


def verify_modrinth_version(slug: str, version, loaders: list[str], *, timeout: int, retries: int) -> None:
    version_loaders = set(version.get("loaders") or [])
    if not version_loaders.intersection(loaders):
        raise RuntimeError(
            f"Modrinth version {version.get('id')} for {slug} has loaders "
            f"{sorted(version_loaders)}, expected one of {loaders}"
        )

    project = get_json(f"https://api.modrinth.com/v2/project/{slug}", timeout=timeout, retries=retries)
    if version.get("project_id") != project.get("id"):
        raise RuntimeError(f"Modrinth version {version.get('id')} does not belong to project {slug}")


def choose_modrinth_file_from_version(version) -> tuple[str, str, str, int | None]:
    files = version["files"]
    primary = next((item for item in files if item.get("primary")), files[0])
    version_number = version.get("version_number") or version.get("id") or ""
    return (
        version_number,
        primary["filename"],
        primary["url"],
        primary.get("size"),
    )


def choose_modrinth_file(
    slug: str,
    loaders: list[str],
    game_version: str,
    version_selector: str | None = None,
    *,
    timeout: int,
    retries: int,
) -> tuple[str, str, str, int | None]:
    if version_selector:
        version = modrinth_version_by_id(version_selector, timeout=timeout, retries=retries)
        if version is not None:
            verify_modrinth_version(slug, version, loaders, timeout=timeout, retries=retries)
            return choose_modrinth_file_from_version(version)

    resolved_game_version = version_selector or game_version
    versions = modrinth_versions(slug, loaders, resolved_game_version, timeout=timeout, retries=retries)
    if not versions:
        raise RuntimeError(f"no Modrinth versions for {slug} {loaders} {resolved_game_version}")

    releases = [item for item in versions if item.get("version_type") == "release"]
    version = (releases or versions)[0]
    return choose_modrinth_file_from_version(version)


def modrinth_task(
    server: str,
    category: str,
    slug: str,
    dest_dir: Path,
    loaders: list[str],
    version_selector: str | None = None,
    *,
    timeout: int,
    retries: int,
) -> DownloadTask:
    version, filename, url, size = choose_modrinth_file(
        slug,
        loaders,
        MC_VERSION,
        version_selector,
        timeout=timeout,
        retries=retries,
    )
    return DownloadTask(
        server=server,
        category=category,
        name=slug,
        version=version,
        url=url,
        dest=dest_dir / filename,
        group=f"{server}/{category}",
        size=size,
    )


def local_artifact_entry(slug: str) -> str | None:
    prefix = "local:"
    if not slug.startswith(prefix):
        return None
    name = slug[len(prefix) :].strip()
    if not name:
        raise RuntimeError("local artifact entry is missing a jar filename")
    if "/" in name or "\\" in name:
        raise RuntimeError(f"local artifact entry must be a filename, not a path: {slug}")
    if not name.endswith(".jar"):
        raise RuntimeError(f"local artifact entry must end with .jar: {slug}")
    return name


def github_release_entry(entry: str) -> GitHubReleaseSpec | None:
    prefix = "github:"
    if not entry.startswith(prefix):
        return None

    value = entry[len(prefix) :].strip()
    asset: str | None = None
    if "#" in value:
        value, asset = value.split("#", 1)
        asset = asset.strip() or None

    repo_ref, separator, tag = value.partition("@")
    if not separator or not tag.strip():
        raise RuntimeError(f"GitHub artifact entry must include a release tag: {entry}")

    parts = [part.strip() for part in repo_ref.split("/", 1)]
    if len(parts) != 2 or not all(parts):
        raise RuntimeError(f"GitHub artifact entry must use owner/repo: {entry}")

    return GitHubReleaseSpec(owner=parts[0], repo=parts[1], tag=tag.strip(), asset=asset)


def github_release(spec: GitHubReleaseSpec, *, timeout: int, retries: int):
    if spec.tag == "latest":
        url = f"https://api.github.com/repos/{spec.owner}/{spec.repo}/releases/latest"
    else:
        tag = urllib.parse.quote(spec.tag, safe="")
        url = f"https://api.github.com/repos/{spec.owner}/{spec.repo}/releases/tags/{tag}"
    return get_json(url, timeout=timeout, retries=retries)


def choose_github_release_asset(spec: GitHubReleaseSpec, release) -> tuple[str, str, str, int | None]:
    assets = release.get("assets") or []
    if spec.asset:
        matches = [asset for asset in assets if asset.get("name") == spec.asset]
    else:
        matches = [asset for asset in assets if str(asset.get("name", "")).endswith(".jar")]

    if not matches:
        wanted = spec.asset or "*.jar"
        raise RuntimeError(f"no GitHub release asset {wanted} for {spec.owner}/{spec.repo}@{spec.tag}")
    if len(matches) > 1 and spec.asset is None:
        names = ", ".join(str(asset.get("name")) for asset in matches)
        raise RuntimeError(f"multiple jar assets for {spec.owner}/{spec.repo}@{spec.tag}: {names}")

    asset = matches[0]
    return (
        release.get("tag_name") or spec.tag,
        asset["name"],
        asset["browser_download_url"],
        asset.get("size"),
    )


def github_release_task(
    server: str,
    category: str,
    spec: GitHubReleaseSpec,
    dest_dir: Path,
    *,
    timeout: int,
    retries: int,
) -> DownloadTask:
    release = github_release(spec, timeout=timeout, retries=retries)
    version, filename, url, size = choose_github_release_asset(spec, release)
    return DownloadTask(
        server=server,
        category=category,
        name=spec.repo,
        version=version,
        url=url,
        dest=dest_dir / filename,
        group=f"{server}/{category}",
        size=size,
    )


def make_jobs(args: argparse.Namespace) -> tuple[list[ResolveJob], dict[str, set[Path]]]:
    jobs: list[ResolveJob] = []
    cleanup_groups: dict[str, set[Path]] = {}

    def add_job(server: str, category: str, name: str, fn: Callable[[], DownloadTask]) -> None:
        jobs.append(ResolveJob(server=server, category=category, name=name, fn=lambda: [fn()]))

    add_job(
        "velocity",
        "server",
        "velocity",
        lambda: paper_server_task(
            "velocity",
            "velocity",
            ARTIFACTS / "velocity" / "server.jar",
            os.environ.get("VELOCITY_VERSION") or None,
            timeout=args.timeout,
            retries=args.retries,
        ),
    )
    add_job(
        "lobby",
        "server",
        "paper",
        lambda: paper_server_task(
            "lobby",
            "paper",
            ARTIFACTS / "lobby" / "server.jar",
            MC_VERSION,
            timeout=args.timeout,
            retries=args.retries,
        ),
    )
    for server in ("survival", "mirror", "creative"):
        add_job(
            server,
            "server",
            "fabric",
            lambda server=server: fabric_server_task(server, timeout=args.timeout, retries=args.retries),
        )

    server_mods = {
        "survival": configured_projects("survival", "mods", DEFAULT_FABRIC_MODS),
        "mirror": configured_projects("mirror", "mods", configured_projects("survival", "mods", DEFAULT_FABRIC_MODS)),
        "creative": configured_projects("creative", "mods", DEFAULT_CREATIVE_MODS),
    }
    for server, slugs in server_mods.items():
        group = f"{server}/mods"
        cleanup_groups[group] = set()
        dest_dir = ARTIFACTS / server / "mods"
        for entry in slugs:
            github_spec = github_release_entry(entry)
            if github_spec is not None:
                add_job(
                    server,
                    "mods",
                    entry,
                    lambda server=server, github_spec=github_spec, dest_dir=dest_dir: github_release_task(
                        server,
                        "mods",
                        github_spec,
                        dest_dir,
                        timeout=args.timeout,
                        retries=args.retries,
                    ),
                )
                continue

            slug, version_selector = split_modrinth_entry(entry)
            add_job(
                server,
                "mods",
                entry,
                lambda server=server, slug=slug, version_selector=version_selector, dest_dir=dest_dir: modrinth_task(
                    server,
                    "mods",
                    slug,
                    dest_dir,
                    ["fabric"],
                    version_selector,
                    timeout=args.timeout,
                    retries=args.retries,
                ),
            )

    velocity_plugins = configured_projects("velocity", "plugins", DEFAULT_VELOCITY_PLUGINS)
    if velocity_plugins:
        group = "velocity/plugins"
        cleanup_groups[group] = set()
        dest_dir = ARTIFACTS / "velocity" / "plugins"
        for entry in velocity_plugins:
            local_name = local_artifact_entry(entry)
            if local_name is not None:
                cleanup_groups[group].add(dest_dir / local_name)
                continue
            github_spec = github_release_entry(entry)
            if github_spec is not None:
                add_job(
                    "velocity",
                    "plugins",
                    entry,
                    lambda github_spec=github_spec, dest_dir=dest_dir: github_release_task(
                        "velocity",
                        "plugins",
                        github_spec,
                        dest_dir,
                        timeout=args.timeout,
                        retries=args.retries,
                    ),
                )
                continue

            slug, version_selector = split_modrinth_entry(entry)
            add_job(
                "velocity",
                "plugins",
                entry,
                lambda slug=slug, version_selector=version_selector, dest_dir=dest_dir: modrinth_task(
                    "velocity",
                    "plugins",
                    slug,
                    dest_dir,
                    ["velocity"],
                    version_selector,
                    timeout=args.timeout,
                    retries=args.retries,
                ),
            )

    server_plugins = {
        "lobby": configured_projects("lobby", "plugins", DEFAULT_LOBBY_PLUGINS),
        "featured": configured_projects("featured", "plugins", []),
    }
    for server, slugs in server_plugins.items():
        if not slugs:
            continue
        group = f"{server}/plugins"
        cleanup_groups[group] = set()
        dest_dir = ARTIFACTS / server / "plugins"
        for entry in slugs:
            github_spec = github_release_entry(entry)
            if github_spec is not None:
                add_job(
                    server,
                    "plugins",
                    entry,
                    lambda server=server, github_spec=github_spec, dest_dir=dest_dir: github_release_task(
                        server,
                        "plugins",
                        github_spec,
                        dest_dir,
                        timeout=args.timeout,
                        retries=args.retries,
                    ),
                )
                continue

            slug, version_selector = split_modrinth_entry(entry)
            add_job(
                server,
                "plugins",
                entry,
                lambda server=server, slug=slug, version_selector=version_selector, dest_dir=dest_dir: modrinth_task(
                    server,
                    "plugins",
                    slug,
                    dest_dir,
                    ["paper"],
                    version_selector,
                    timeout=args.timeout,
                    retries=args.retries,
                ),
            )

    return jobs, cleanup_groups


def task_sort_key(task: DownloadTask) -> tuple[int, int, str, str]:
    return (
        SERVER_ORDER.get(task.server, 99),
        CATEGORY_ORDER.get(task.category, 99),
        task.category,
        task.name,
    )


def resolve_one(job: ResolveJob) -> ResolveResult:
    start = time.monotonic()
    try:
        return ResolveResult(
            job=job,
            tasks=job.fn(),
            status="ok",
            elapsed=time.monotonic() - start,
        )
    except RuntimeError as exc:
        return ResolveResult(
            job=job,
            tasks=[],
            status="skipped",
            message=str(exc),
            elapsed=time.monotonic() - start,
        )
    except Exception as exc:
        return ResolveResult(
            job=job,
            tasks=[],
            status="failed",
            message=str(exc),
            elapsed=time.monotonic() - start,
        )


def resolve_plan(args: argparse.Namespace) -> tuple[list[DownloadTask], dict[str, set[Path]]]:
    jobs, cleanup_groups = make_jobs(args)
    workers = min(max(1, args.metadata_workers), len(jobs))

    log("Resolve")
    log(f"  Minecraft {MC_VERSION}; {len(jobs)} metadata jobs; {workers} workers")

    tasks: list[DownloadTask] = []
    failed: list[ResolveResult] = []

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        future_map = {pool.submit(resolve_one, job): job for job in jobs}
        done = 0
        total = len(jobs)
        for future in concurrent.futures.as_completed(future_map):
            result = future.result()
            done += 1

            if result.status == "ok":
                tasks.extend(result.tasks)
                log(f"  [{done:02d}/{total:02d}] ok   {result.job.label} ({format_duration(result.elapsed)})")
            elif result.status == "skipped":
                warn(f"[{done:02d}/{total:02d}] skip {result.job.label}: {result.message}")
            else:
                failed.append(result)
                warn(f"[{done:02d}/{total:02d}] fail {result.job.label}: {result.message}")

    if failed:
        raise RuntimeError(f"metadata resolve failed for {len(failed)} job(s)")

    tasks.sort(key=task_sort_key)
    for index, task in enumerate(tasks, start=1):
        task.index = index
        task.total = len(tasks)
        if task.group:
            cleanup_groups.setdefault(task.group, set()).add(task.dest)

    return tasks, cleanup_groups


def fill_missing_sizes(tasks: list[DownloadTask], *, workers: int, timeout: int) -> None:
    pending = [task for task in tasks if task.size is None]
    if not pending:
        return

    log("")
    log(f"Size checks: {len(pending)} unknown file(s); {min(workers, len(pending))} workers")

    with concurrent.futures.ThreadPoolExecutor(max_workers=min(workers, len(pending))) as pool:
        future_map = {
            pool.submit(head_size, task.url, timeout=timeout): task
            for task in pending
        }
        done = 0
        for future in concurrent.futures.as_completed(future_map):
            task = future_map[future]
            done += 1
            try:
                task.size = future.result()
                log(f"  [{done:02d}/{len(pending):02d}] {task.server}/{task.category}/{task.name}: {format_bytes(task.size)}")
            except Exception as exc:
                warn(f"size check skipped for {task.label}: {exc}")


def existing_file_matches(task: DownloadTask) -> bool:
    if not task.dest.exists() or task.dest.stat().st_size <= 0:
        return False
    if task.size is None:
        return True
    return task.dest.stat().st_size == task.size


def server_groups(tasks: list[DownloadTask]) -> dict[str, list[DownloadTask]]:
    grouped = {server: [] for server in SERVERS}
    for task in tasks:
        grouped.setdefault(task.server, []).append(task)
    return grouped


def print_plan(tasks: list[DownloadTask], *, workers: int, force: bool) -> None:
    known_total = sum(task.size or 0 for task in tasks)
    known_count = sum(1 for task in tasks if task.size is not None)
    existing_count = sum(1 for task in tasks if existing_file_matches(task))
    fetch_count = len(tasks) if force else len(tasks) - existing_count

    log("")
    log("Plan")
    log(f"  files: {len(tasks)} total, {fetch_count} to fetch, {existing_count} already present")
    log(f"  download workers: {workers}")
    log(f"  known size: {format_bytes(known_total)} across {known_count}/{len(tasks)} files")

    for server, items in server_groups(tasks).items():
        if not items:
            continue
        server_fetch = sum(1 for task in items if force or not existing_file_matches(task))
        server_skip = len(items) - server_fetch
        server_size = sum(task.size or 0 for task in items)
        log("")
        log(f"  {server}: {len(items)} file(s), {server_fetch} fetch, {server_skip} skip, {format_bytes(server_size)} known")

        for task in items:
            action = "fetch" if force or not existing_file_matches(task) else "skip "
            filename = task.dest.name
            log(
                f"    {action} {task.category:<7} {task.name:<18} "
                f"{filename} ({format_bytes(task.size)})"
            )
    log("")


def download_one(task: DownloadTask, *, force: bool, timeout: int, retries: int) -> DownloadResult:
    if not force and existing_file_matches(task):
        bytes_written = task.dest.stat().st_size
        emit(
            f"skip  [{task.index:02d}/{task.total:02d}] {task.server}/{task.category}/{task.name}: "
            f"{format_bytes(bytes_written)} already exists"
        )
        return DownloadResult(task=task, status="skipped", bytes_written=bytes_written)

    task.dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = task.dest.with_name(task.dest.name + ".tmp")

    for attempt in range(1, retries + 1):
        start = time.monotonic()
        bytes_written = 0
        try:
            if tmp.exists():
                tmp.unlink()

            req = urllib.request.Request(task.url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=timeout) as response:
                total = task.size
                raw_total = response.headers.get("Content-Length")
                if total is None and raw_total:
                    total = int(raw_total)
                    task.size = total

                emit(
                    f"start [{task.index:02d}/{task.total:02d}] {task.server}/{task.category}/{task.name}: "
                    f"{format_bytes(total)} -> {relative(task.dest)}"
                )

                last_progress = start
                with tmp.open("wb") as handle:
                    while True:
                        chunk = response.read(CHUNK_SIZE)
                        if not chunk:
                            break
                        handle.write(chunk)
                        bytes_written += len(chunk)

                        now = time.monotonic()
                        if now - last_progress >= PROGRESS_INTERVAL_SECONDS:
                            elapsed = max(now - start, 0.001)
                            speed = bytes_written / elapsed
                            emit(
                                f"  [{task.index:02d}/{task.total:02d}] "
                                f"{progress_bar(bytes_written, total)} "
                                f"{format_bytes(bytes_written)}/{format_bytes(total)} "
                                f"{format_bytes(int(speed))}/s {task.server}/{task.name}"
                            )
                            last_progress = now

            if total is not None and bytes_written != total:
                if tmp.exists():
                    tmp.unlink()
                message = f"incomplete download: got {format_bytes(bytes_written)}, expected {format_bytes(total)}"
                if attempt >= retries:
                    emit(f"fail  [{task.index:02d}/{task.total:02d}] {task.label}: {message}", stderr=True)
                    return DownloadResult(task=task, status="failed", bytes_written=bytes_written, message=message)
                delay = retry_delay(attempt)
                warn(f"download retry {attempt}/{retries}: {task.label}: {message}; waiting {delay:.0f}s")
                time.sleep(delay)
                continue

            tmp.replace(task.dest)
            elapsed = time.monotonic() - start
            emit(
                f"done  [{task.index:02d}/{task.total:02d}] {task.server}/{task.category}/{task.name}: "
                f"{format_bytes(bytes_written)} in {format_duration(elapsed)}"
            )
            return DownloadResult(task=task, status="downloaded", bytes_written=bytes_written)

        except urllib.error.HTTPError as exc:
            if tmp.exists():
                tmp.unlink()
            if attempt >= retries or not should_retry_http(exc):
                message = f"HTTP {exc.code}: {task.url}"
                emit(f"fail  [{task.index:02d}/{task.total:02d}] {task.label}: {message}", stderr=True)
                return DownloadResult(task=task, status="failed", bytes_written=bytes_written, message=message)
            delay = retry_delay(attempt)
            warn(f"download retry {attempt}/{retries}: HTTP {exc.code} {task.label}; waiting {delay:.0f}s")
            time.sleep(delay)

        except (urllib.error.URLError, TimeoutError, ssl.SSLError) as exc:
            if tmp.exists():
                tmp.unlink()
            if attempt >= retries:
                message = str(exc)
                emit(f"fail  [{task.index:02d}/{task.total:02d}] {task.label}: {message}", stderr=True)
                return DownloadResult(task=task, status="failed", bytes_written=bytes_written, message=message)
            delay = retry_delay(attempt)
            warn(f"download retry {attempt}/{retries}: {task.label}: {exc}; waiting {delay:.0f}s")
            time.sleep(delay)

    return DownloadResult(task=task, status="failed", message="unreachable retry path")


def skipped_result(task: DownloadTask) -> DownloadResult:
    return DownloadResult(
        task=task,
        status="skipped",
        bytes_written=task.dest.stat().st_size if task.dest.exists() else 0,
    )


def cleanup_stale_jars(groups: dict[str, set[Path]], results: list[DownloadResult]) -> None:
    failed_groups = {result.task.group for result in results if result.status == "failed" and result.task.group}

    for group, expected in groups.items():
        if not expected:
            continue
        if group in failed_groups:
            warn(f"preserving stale jars in artifacts/{group}; at least one download failed")
            continue

        directory = next(iter(expected)).parent
        if not directory.exists():
            continue

        for jar in directory.glob("*.jar"):
            if jar not in expected:
                jar.unlink()
                log(f"removed stale artifact: {relative(jar)}")


def cleanup_temp_files(results: list[DownloadResult]) -> None:
    if any(result.status == "failed" for result in results):
        warn("preserving artifact .tmp files because at least one download failed")
        return

    for tmp in ARTIFACTS.rglob("*.tmp"):
        tmp.unlink()
        log(f"removed stale temp file: {relative(tmp)}")


def print_summary(results: list[DownloadResult]) -> None:
    failed = [result for result in results if result.status == "failed"]
    downloaded = [result for result in results if result.status == "downloaded"]
    skipped = [result for result in results if result.status == "skipped"]

    log("")
    log("Summary")
    for server in SERVERS:
        items = [result for result in results if result.task.server == server]
        if not items:
            continue
        server_downloaded = sum(1 for result in items if result.status == "downloaded")
        server_skipped = sum(1 for result in items if result.status == "skipped")
        server_failed = sum(1 for result in items if result.status == "failed")
        log(
            f"  {server:<9} downloaded {server_downloaded:<2} "
            f"skipped {server_skipped:<2} failed {server_failed:<2}"
        )

    log("")
    log(f"  downloaded: {len(downloaded)}")
    log(f"  skipped: {len(skipped)}")
    log(f"  failed: {len(failed)}")

    if failed:
        log("")
        for result in failed:
            warn(f"{result.task.label}: {result.message}")


def run(args: argparse.Namespace) -> int:
    download_workers = max(1, args.workers)
    size_workers = max(1, args.size_workers)

    log("Artifact fetch")
    log(f"  root: {ROOT}")

    tasks, cleanup_groups = resolve_plan(args)
    if not tasks:
        log("no artifacts configured")
        return 0

    fill_missing_sizes(tasks, workers=size_workers, timeout=args.timeout)
    print_plan(tasks, workers=download_workers, force=args.force)

    if args.plan_only:
        return 0

    fetch_tasks = [task for task in tasks if args.force or not existing_file_matches(task)]
    skipped_tasks = [task for task in tasks if task not in fetch_tasks]
    results: list[DownloadResult] = [skipped_result(task) for task in skipped_tasks]

    if args.verbose and skipped_tasks:
        for task in skipped_tasks:
            emit(
                f"skip  [{task.index:02d}/{task.total:02d}] {task.server}/{task.category}/{task.name}: "
                f"{format_bytes(task.dest.stat().st_size)} already exists"
            )

    if fetch_tasks:
        log("Download")
        with concurrent.futures.ThreadPoolExecutor(max_workers=min(download_workers, len(fetch_tasks))) as pool:
            future_map = {
                pool.submit(
                    download_one,
                    task,
                    force=args.force,
                    timeout=args.download_timeout,
                    retries=args.retries,
                ): task
                for task in fetch_tasks
            }
            for future in concurrent.futures.as_completed(future_map):
                results.append(future.result())
    else:
        log("Download")
        log("  nothing to fetch; all artifacts are already present")

    cleanup_stale_jars(cleanup_groups, results)
    cleanup_temp_files(results)
    print_summary(results)

    if any(result.status == "failed" for result in results):
        return 1

    log("artifact fetch completed")
    return 0


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Fetch Minecraft server, mod, and plugin artifacts.")
    parser.add_argument(
        "--workers",
        type=int,
        default=env_int("ARTIFACT_FETCH_WORKERS", 4),
        help="parallel download workers, default: ARTIFACT_FETCH_WORKERS or 4",
    )
    parser.add_argument(
        "--metadata-workers",
        type=int,
        default=env_int("ARTIFACT_METADATA_WORKERS", 8),
        help="parallel metadata resolve workers, default: ARTIFACT_METADATA_WORKERS or 8",
    )
    parser.add_argument(
        "--size-workers",
        type=int,
        default=env_int("ARTIFACT_SIZE_WORKERS", 8),
        help="parallel HEAD size-check workers, default: ARTIFACT_SIZE_WORKERS or 8",
    )
    parser.add_argument(
        "--retries",
        type=int,
        default=env_int("ARTIFACT_FETCH_RETRIES", 3),
        help="metadata and download retry attempts, default: ARTIFACT_FETCH_RETRIES or 3",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=env_int("ARTIFACT_FETCH_TIMEOUT", 60),
        help="metadata request timeout in seconds, default: ARTIFACT_FETCH_TIMEOUT or 60",
    )
    parser.add_argument(
        "--download-timeout",
        type=int,
        default=env_int("ARTIFACT_DOWNLOAD_TIMEOUT", 180),
        help="download read timeout in seconds, default: ARTIFACT_DOWNLOAD_TIMEOUT or 180",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="download files even when a matching local artifact already exists",
    )
    parser.add_argument(
        "--plan-only",
        "--dry-run",
        action="store_true",
        dest="plan_only",
        help="resolve and print the artifact plan without downloading",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="show Python tracebacks for debugging",
    )
    parser.add_argument(
        "--verbose",
        action="store_true",
        help="print skipped download entries as well as active downloads",
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    if args.debug:
        return run(args)

    try:
        return run(args)
    except KeyboardInterrupt:
        warn("interrupted")
        return 130
    except Exception as exc:
        warn(f"artifact fetch failed: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
