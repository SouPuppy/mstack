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


ROOT = Path(__file__).resolve().parents[2]
ARTIFACTS = ROOT / "artifacts"
MC_VERSION = os.environ.get("MC_VERSION", "1.21.1")

UA = "minecraft-stack-artifact-fetcher/2.0"
CHUNK_SIZE = 1024 * 1024
PROGRESS_INTERVAL_SECONDS = 2.0
RETRYABLE_HTTP = {408, 425, 429, 500, 502, 503, 504}

DEFAULT_FABRIC_MODS = [
    "fabric-api",
    "carpet",
    "carpet-extra",
    "fabricproxy-lite",
    "syncmatica",
    "servux",
]
DEFAULT_LOBBY_PLUGINS = [
    "luckperms",
    "minimotd",
]
DEFAULT_CREATIVE_PLUGINS = [
    "luckperms",
    "worldedit",
    "worldguard",
]

PRINT_LOCK = threading.Lock()


@dataclass
class DownloadTask:
    label: str
    url: str
    dest: Path
    group: str | None = None
    size: int | None = None
    index: int = 0
    total: int = 0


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
    return json.loads(request_bytes(url, timeout=timeout, retries=retries).decode("utf-8"))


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
    project_data = get_json(f"https://api.papermc.io/v2/projects/{project}", timeout=timeout, retries=retries)
    versions = project_data["versions"]

    if version is None:
        stable = [item for item in versions if "SNAPSHOT" not in item]
        version = (stable or versions)[-1]

    version_data = get_json(
        f"https://api.papermc.io/v2/projects/{project}/versions/{version}",
        timeout=timeout,
        retries=retries,
    )
    build = version_data["builds"][-1]

    build_data = get_json(
        f"https://api.papermc.io/v2/projects/{project}/versions/{version}/builds/{build}",
        timeout=timeout,
        retries=retries,
    )
    filename = build_data["downloads"]["application"]["name"]
    return version, build, filename


def papermc_task(
    project: str,
    label: str,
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
        label=f"{label}: {project} {resolved_version} build {build}",
        url=url,
        dest=dest,
    )


def latest_fabric_server(
    *,
    timeout: int,
    retries: int,
) -> tuple[str, str, str]:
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
    return url, loader, installer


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


def choose_modrinth_file(
    slug: str,
    loaders: list[str],
    game_version: str,
    *,
    timeout: int,
    retries: int,
) -> tuple[str, str, str, int | None]:
    versions = modrinth_versions(slug, loaders, game_version, timeout=timeout, retries=retries)
    if not versions:
        raise RuntimeError(f"no Modrinth versions for {slug} {loaders} {game_version}")

    releases = [item for item in versions if item.get("version_type") == "release"]
    version = (releases or versions)[0]
    files = version["files"]
    primary = next((item for item in files if item.get("primary")), files[0])
    return (
        version["version_number"],
        primary["filename"],
        primary["url"],
        primary.get("size"),
    )


def modrinth_task(
    server: str,
    kind: str,
    slug: str,
    dest_dir: Path,
    loaders: list[str],
    *,
    timeout: int,
    retries: int,
) -> DownloadTask | None:
    try:
        version, filename, url, size = choose_modrinth_file(
            slug,
            loaders,
            MC_VERSION,
            timeout=timeout,
            retries=retries,
        )
    except RuntimeError as exc:
        warn(f"skipping {server} {kind} project {slug}: {exc}")
        return None

    return DownloadTask(
        label=f"{server} {kind}: {slug} {version}",
        url=url,
        dest=dest_dir / filename,
        group=f"{server}/{kind}",
        size=size,
    )


def build_plan(args: argparse.Namespace) -> tuple[list[DownloadTask], dict[str, set[Path]]]:
    tasks: list[DownloadTask] = []
    cleanup_groups: dict[str, set[Path]] = {}

    log(f"resolving artifacts for Minecraft {MC_VERSION}")

    log("  resolve velocity server jar")
    tasks.append(
        papermc_task(
            "velocity",
            "velocity server",
            ARTIFACTS / "velocity" / "server.jar",
            os.environ.get("VELOCITY_VERSION") or None,
            timeout=args.timeout,
            retries=args.retries,
        )
    )
    log("  resolve lobby Paper server jar")
    tasks.append(
        papermc_task(
            "paper",
            "lobby server",
            ARTIFACTS / "lobby" / "server.jar",
            MC_VERSION,
            timeout=args.timeout,
            retries=args.retries,
        )
    )
    log("  resolve creative Paper server jar")
    tasks.append(
        papermc_task(
            "paper",
            "creative server",
            ARTIFACTS / "creative" / "server.jar",
            MC_VERSION,
            timeout=args.timeout,
            retries=args.retries,
        )
    )

    log("  resolve Fabric server launcher")
    fabric_url, loader, installer = latest_fabric_server(timeout=args.timeout, retries=args.retries)
    for server in ("survival", "mirror"):
        tasks.append(
            DownloadTask(
                label=f"{server} server: fabric loader {loader} installer {installer}",
                url=fabric_url,
                dest=ARTIFACTS / server / "server.jar",
            )
        )

    server_mods = {
        "survival": configured_projects("survival", "mods", DEFAULT_FABRIC_MODS),
        "mirror": configured_projects("mirror", "mods", configured_projects("survival", "mods", DEFAULT_FABRIC_MODS)),
    }
    for server, slugs in server_mods.items():
        group = f"{server}/mods"
        cleanup_groups[group] = set()
        dest_dir = ARTIFACTS / server / "mods"
        for slug in slugs:
            log(f"  resolve {server} mod {slug}")
            task = modrinth_task(
                server,
                "mods",
                slug,
                dest_dir,
                ["fabric"],
                timeout=args.timeout,
                retries=args.retries,
            )
            if task:
                tasks.append(task)
                cleanup_groups[group].add(task.dest)

    server_plugins = {
        "lobby": configured_projects("lobby", "plugins", DEFAULT_LOBBY_PLUGINS),
        "creative": configured_projects("creative", "plugins", DEFAULT_CREATIVE_PLUGINS),
        "featured": configured_projects("featured", "plugins", []),
    }
    for server, slugs in server_plugins.items():
        if not slugs:
            continue
        group = f"{server}/plugins"
        cleanup_groups[group] = set()
        dest_dir = ARTIFACTS / server / "plugins"
        for slug in slugs:
            log(f"  resolve {server} plugin {slug}")
            task = modrinth_task(
                server,
                "plugins",
                slug,
                dest_dir,
                ["paper"],
                timeout=args.timeout,
                retries=args.retries,
            )
            if task:
                tasks.append(task)
                cleanup_groups[group].add(task.dest)

    for index, task in enumerate(tasks, start=1):
        task.index = index
        task.total = len(tasks)

    return tasks, cleanup_groups


def fill_missing_sizes(tasks: list[DownloadTask], *, workers: int, timeout: int) -> None:
    pending = [task for task in tasks if task.size is None]
    if not pending:
        return

    with concurrent.futures.ThreadPoolExecutor(max_workers=min(workers, len(pending))) as pool:
        future_map = {
            pool.submit(head_size, task.url, timeout=timeout): task
            for task in pending
        }
        for future in concurrent.futures.as_completed(future_map):
            task = future_map[future]
            try:
                task.size = future.result()
            except Exception as exc:
                warn(f"size check skipped for {task.label}: {exc}")


def existing_file_matches(task: DownloadTask) -> bool:
    if not task.dest.exists() or task.dest.stat().st_size <= 0:
        return False
    if task.size is None:
        return True
    return task.dest.stat().st_size == task.size


def print_plan(tasks: list[DownloadTask], *, workers: int, force: bool) -> None:
    known_total = sum(task.size or 0 for task in tasks)
    known_count = sum(1 for task in tasks if task.size is not None)
    existing_count = sum(1 for task in tasks if existing_file_matches(task))
    fetch_count = len(tasks) if force else len(tasks) - existing_count

    log("")
    log("artifact download plan")
    log(f"  minecraft version: {MC_VERSION}")
    log(f"  files: {len(tasks)} total, {fetch_count} to fetch, {existing_count} already present")
    log(f"  workers: {workers}")
    if known_count:
        log(f"  known size: {format_bytes(known_total)} across {known_count}/{len(tasks)} files")
    else:
        log("  known size: unknown")
    log("")

    for task in tasks:
        action = "fetch"
        if not force and existing_file_matches(task):
            action = "skip "
        log(
            f"  [{task.index:02d}/{task.total:02d}] {action} "
            f"{task.label} -> {relative(task.dest)} ({format_bytes(task.size)})"
        )
    log("")


def download_one(task: DownloadTask, *, force: bool, timeout: int, retries: int) -> DownloadResult:
    if not force and existing_file_matches(task):
        bytes_written = task.dest.stat().st_size
        emit(
            f"skip  [{task.index:02d}/{task.total:02d}] {task.label}: "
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
                    f"start [{task.index:02d}/{task.total:02d}] {task.label}: "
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
                                f"{format_bytes(int(speed))}/s {task.label}"
                            )
                            last_progress = now

            tmp.replace(task.dest)
            elapsed = time.monotonic() - start
            emit(
                f"done  [{task.index:02d}/{task.total:02d}] {task.label}: "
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


def run(args: argparse.Namespace) -> int:
    workers = max(1, args.workers)

    tasks, cleanup_groups = build_plan(args)
    if not tasks:
        log("no artifacts configured")
        return 0

    fill_missing_sizes(tasks, workers=workers, timeout=args.timeout)
    print_plan(tasks, workers=workers, force=args.force)

    if args.plan_only:
        return 0

    results: list[DownloadResult] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(workers, len(tasks))) as pool:
        future_map = {
            pool.submit(
                download_one,
                task,
                force=args.force,
                timeout=args.download_timeout,
                retries=args.retries,
            ): task
            for task in tasks
        }
        for future in concurrent.futures.as_completed(future_map):
            results.append(future.result())

    cleanup_stale_jars(cleanup_groups, results)
    cleanup_temp_files(results)

    failed = [result for result in results if result.status == "failed"]
    downloaded = [result for result in results if result.status == "downloaded"]
    skipped = [result for result in results if result.status == "skipped"]

    log("")
    log("artifact fetch summary")
    log(f"  downloaded: {len(downloaded)}")
    log(f"  skipped: {len(skipped)}")
    log(f"  failed: {len(failed)}")

    if failed:
        log("")
        for result in failed:
            warn(f"{result.task.label}: {result.message}")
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
        action="store_true",
        help="resolve and print the artifact plan without downloading",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="show Python tracebacks for debugging",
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
