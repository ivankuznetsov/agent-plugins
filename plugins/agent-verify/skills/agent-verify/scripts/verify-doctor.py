#!/usr/bin/env python3
"""Portable contract validator for project-owned .verify/ and .hive/verify/ adapters.

Validates static contract hygiene, v1 schema conformance, checkout immutability,
and (with --live) an end-to-end disposable lifecycle smoke test:
  negative empty-dir doctor -> launch -> positive doctor -> evidence survival
  outside --data-dir -> idempotent double cleanup -> post-cleanup doctor.

Zero external dependencies (Python 3.10+ standard library only).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import socket
import stat
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path, PurePosixPath
from typing import Any
from urllib.parse import unquote


SURFACES = frozenset({"web", "cli", "api", "worker"})
NETWORK_SURFACES = frozenset({"web", "api"})
REQUIRED_CAPABILITIES = frozenset({"launch", "doctor", "cleanup"})

CAPABILITY_RE = re.compile(r"^[a-z][a-z0-9_-]*$")
SHA_RE = re.compile(r"^(?:[a-f0-9]{40}|[a-f0-9]{64})$")
BASE_URL_RE = re.compile(r"^http://127\.0\.0\.1:([1-9][0-9]{0,4})$")
INSTANCE_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,128}$")
ENV_KEY_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
CONTAINER_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$")
MARKDOWN_LINK_RE = re.compile(r"\[[^\]]*\]\(([^)]+)\)")

SECRET_ENV_RE = re.compile(
    r"(?:^|_)(?:TOKEN|SECRET|PASSWORD|PASSWD|API_KEY|ACCESS_KEY|PRIVATE_KEY|"
    r"CREDENTIAL|CREDENTIALS|AUTH_TOKEN|COOKIE|SESSION_KEY)$|"
    r"^(?:AWS_|OPENAI_|ANTHROPIC_|GEMINI_|GOOGLE_API|GITHUB_TOKEN|GH_TOKEN|"
    r"STRIPE_|SSH_AUTH_SOCK|NPM_TOKEN|PYPI_TOKEN|RUBYGEMS_API_KEY|SCREENOTE_TOKEN)",
    re.IGNORECASE,
)

STUB_PATTERNS = (
    (re.compile(r"\bREPLACE_ME\b"), "REPLACE_ME placeholder"),
    (re.compile(r"\bYOUR_[A-Z0-9_]+_HERE\b"), "YOUR_*_HERE placeholder"),
    (re.compile(r"(?m)^\s*(?:#|//|<!--)?\s*(?:TODO|FIXME)\s*:"), "TODO/FIXME marker"),
    (re.compile(r"<\s*(?:fill\s+in|todo|replace\s+me)\b[^>]*>", re.IGNORECASE), "unfilled template placeholder"),
    (re.compile(r"\bplaceholder\s+stub\b", re.IGNORECASE), "placeholder stub marker"),
)

SCHEMA_FAMILIES = {
    "verify": {
        "adapter": "verify-adapter",
        "launch": "verify-launch",
        "doctor": "verify-adapter-doctor",
    },
    "hive": {
        "adapter": "hive-verify-adapter",
        "launch": "hive-verify-launch",
        "doctor": "hive-verify-adapter-doctor",
    },
}

SKIP_WALK_DIRS = frozenset({".git", "node_modules", ".venv", "venv", "__pycache__"})


def _is_within(path: Path, root: Path) -> bool:
    try:
        path.relative_to(root)
        return True
    except ValueError:
        return False


def _has_symlink_component(root: Path, relative: Path) -> bool:
    current = root
    for part in relative.parts:
        current = current / part
        if current.is_symlink():
            return True
    return False


def _git(repo: Path, *args: str, timeout: float = 10.0) -> subprocess.CompletedProcess[str] | None:
    try:
        return subprocess.run(
            ["git", "-C", str(repo), *args],
            stdin=subprocess.DEVNULL,
            text=True,
            capture_output=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None


def _git_head_sha(repo: Path) -> str | None:
    res = _git(repo, "rev-parse", "--verify", "HEAD")
    if res is None or res.returncode != 0:
        return None
    sha = res.stdout.strip()
    return sha if SHA_RE.fullmatch(sha) else None


def _is_git_worktree(repo: Path) -> bool:
    res = _git(repo, "rev-parse", "--is-inside-work-tree")
    return res is not None and res.returncode == 0 and res.stdout.strip() == "true"


def _file_fingerprint(path: Path) -> tuple[str, int, str]:
    try:
        st = os.lstat(path)
    except OSError:
        return ("missing", 0, "")
    if stat.S_ISLNK(st.st_mode):
        try:
            target = os.readlink(path)
        except OSError:
            target = ""
        return ("symlink", st.st_mode, target)
    if stat.S_ISDIR(st.st_mode):
        return ("dir", st.st_mode, "")
    if stat.S_ISREG(st.st_mode):
        digest = hashlib.sha256()
        try:
            with path.open("rb") as handle:
                while chunk := handle.read(65536):
                    digest.update(chunk)
        except OSError:
            return ("unreadable", st.st_mode, "")
        return ("file", st.st_mode, digest.hexdigest())
    return ("other", st.st_mode, "")


def _snapshot_checkout(repo: Path, verify_dir: Path | None) -> dict[str, Any]:
    """Capture checkout state to prove adapters do not mutate the repository."""

    verify_files: dict[str, tuple[str, int, str]] = {}
    if verify_dir is not None and verify_dir.exists() and not verify_dir.is_symlink():
        for item in sorted(verify_dir.rglob("*")):
            rel = item.relative_to(repo).as_posix()
            verify_files[rel] = _file_fingerprint(item)

    if _is_git_worktree(repo):
        head = _git_head_sha(repo)
        index_hash = None
        index_res = _git(repo, "rev-parse", "--git-path", "index")
        if index_res and index_res.returncode == 0:
            raw_index = index_res.stdout.strip()
            index_path = Path(raw_index) if os.path.isabs(raw_index) else (repo / raw_index)
            index_hash = _file_fingerprint(index_path)

        status_res = _git(repo, "status", "--porcelain=v1", "--untracked-files=all", "-z")
        entries: dict[str, tuple[str, tuple[str, int, str]]] = {}
        if status_res and status_res.returncode == 0:
            tokens = status_res.stdout.split("\0")
            idx = 0
            while idx < len(tokens):
                entry = tokens[idx]
                idx += 1
                if not entry:
                    continue
                code = entry[:2]
                rel = entry[3:]
                if code[0] in ("R", "C") or code[1] in ("R", "C"):
                    idx += 1
                entries[rel] = (code, _file_fingerprint(repo / rel))
        return {
            "mode": "git",
            "head": head,
            "index": index_hash,
            "status": entries,
            "verify_files": verify_files,
        }

    tree: dict[str, tuple[str, int, str]] = {}
    for root, dirs, files in os.walk(repo):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_WALK_DIRS)
        root_path = Path(root)
        for name in sorted(files):
            full = root_path / name
            rel = full.relative_to(repo).as_posix()
            tree[rel] = _file_fingerprint(full)
    return {"mode": "fs", "tree": tree, "verify_files": verify_files}


def _detect_surfaces(repo: Path) -> list[str]:
    """Deterministic best-effort surface hints for operator diagnostics."""

    detected: set[str] = set()
    pkg_json = repo / "package.json"
    if pkg_json.is_file() and not pkg_json.is_symlink():
        try:
            pkg = json.loads(pkg_json.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            pkg = {}
        if isinstance(pkg, dict):
            if pkg.get("bin"):
                detected.add("cli")
            scripts = pkg.get("scripts")
            if isinstance(scripts, dict):
                script_blob = " ".join(str(v) for v in scripts.values()).lower()
                if any(tok in script_blob for tok in ("next", "vite", "astro", "nuxt", "webpack", "dev", "start", "serve")):
                    detected.add("web")
            deps = {}
            for key in ("dependencies", "devDependencies"):
                if isinstance(pkg.get(key), dict):
                    deps.update(pkg[key])
            dep_names = {str(k).lower() for k in deps}
            if dep_names & {"react", "vue", "svelte", "next", "nuxt", "astro", "@remix-run/react"}:
                detected.add("web")
            if dep_names & {"express", "fastify", "koa", "hono", "@nestjs/core"}:
                detected.add("api")

    gemfile = repo / "Gemfile"
    if gemfile.is_file() and not gemfile.is_symlink():
        text = gemfile.read_text(encoding="utf-8", errors="ignore").lower()
        if "rails" in text or "sinatra" in text or "puma" in text:
            detected.add("web")
        if "sidekiq" in text or "solid_queue" in text or "good_job" in text:
            detected.add("worker")

    pyproject = repo / "pyproject.toml"
    if pyproject.is_file() and not pyproject.is_symlink():
        text = pyproject.read_text(encoding="utf-8", errors="ignore").lower()
        if "[project.scripts]" in text or "[tool.poetry.scripts]" in text:
            detected.add("cli")
        if any(tok in text for tok in ("fastapi", "flask", "django", "starlette", "uvicorn")):
            detected.add("api")
        if any(tok in text for tok in ("celery", "dramatiq", "rq", "arq")):
            detected.add("worker")

    if (repo / "bin").is_dir() or (repo / "cmd").is_dir():
        detected.add("cli")
    if (repo / "app" / "views").is_dir() or (repo / "public" / "index.html").is_file():
        detected.add("web")

    return sorted(detected)


def _sanitized_env(tmpdir: Path, run_id: str) -> dict[str, str]:
    env: dict[str, str] = {}
    for key, value in os.environ.items():
        if SECRET_ENV_RE.search(key):
            continue
        env[key] = value
    env["TMPDIR"] = str(tmpdir)
    env["VERIFY_RUN_ID"] = run_id
    env["HIVE_VERIFY_RUN_ID"] = run_id
    return env


def _strip_fenced_code(markdown: str) -> str:
    out: list[str] = []
    in_fence = False
    fence_char = ""
    for line in markdown.splitlines():
        stripped = line.lstrip()
        if not in_fence and (stripped.startswith("```") or stripped.startswith("~~~")):
            in_fence = True
            fence_char = stripped[:3]
            continue
        if in_fence and stripped.startswith(fence_char):
            in_fence = False
            fence_char = ""
            continue
        if not in_fence:
            out.append(line)
    return "\n".join(out)


def _parse_frontmatter(markdown: str) -> tuple[dict[str, str], str]:
    lines = markdown.replace("\r\n", "\n").splitlines()
    if not lines or lines[0].strip() != "---":
        return {}, markdown
    end = -1
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end = idx
            break
    if end < 0:
        return {}, markdown
    fm: dict[str, str] = {}
    current_key: str | None = None
    for line in lines[1:end]:
        if re.match(r"^[A-Za-z0-9_-]+\s*:", line):
            key, val = line.split(":", 1)
            current_key = key.strip()
            raw = val.strip()
            if raw in {">", ">-", ">+", "|", "|-", "|+"}:
                fm[current_key] = ""
            else:
                fm[current_key] = raw.strip('"').strip("'")
        elif current_key and (line.startswith(" ") or line.startswith("\t")):
            extra = line.strip()
            if extra:
                fm[current_key] = (fm[current_key] + " " + extra).strip()
    body = "\n".join(lines[end + 1 :]).strip()
    return fm, body


def _parse_single_json(stdout: str) -> tuple[dict[str, Any] | None, str | None]:
    stripped = stdout.strip()
    if not stripped:
        return None, "stdout was empty (expected one JSON object)"
    try:
        payload = json.loads(stripped)
    except json.JSONDecodeError as exc:
        return None, f"stdout is not valid JSON: {exc}"
    if not isinstance(payload, dict):
        return None, f"expected JSON object, got {type(payload).__name__}"
    return payload, None


def _allowed_schema_names(kind: str, family_policy: str) -> dict[str, str]:
    if family_policy == "auto":
        return {names[kind]: fam for fam, names in SCHEMA_FAMILIES.items()}
    return {SCHEMA_FAMILIES[family_policy][kind]: family_policy}


def _validate_surfaces(value: Any, label: str) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    if not isinstance(value, list) or not value:
        return [], [f"{label}: must be a non-empty array"]
    seen: set[str] = set()
    surfaces: list[str] = []
    for item in value:
        if type(item) is not str or item not in SURFACES:
            errors.append(f"{label}: invalid surface {item!r} (expected subset of {sorted(SURFACES)})")
            continue
        if item in seen:
            errors.append(f"{label}: duplicate surface {item!r}")
            continue
        seen.add(item)
        surfaces.append(item)
    return surfaces, errors


def validate_info_payload(
    payload: dict[str, Any], family_policy: str
) -> tuple[str | None, list[str], list[str], list[str]]:
    errors: list[str] = []
    allowed_keys = {"schema", "schema_version", "surfaces", "capabilities"}
    extra = sorted(set(payload) - allowed_keys)
    if extra:
        errors.append(f"info: unexpected keys {extra}")
    missing = sorted(allowed_keys - set(payload))
    if missing:
        errors.append(f"info: missing required keys {missing}")

    allowed_schemas = _allowed_schema_names("adapter", family_policy)
    schema = payload.get("schema")
    detected_family = allowed_schemas.get(schema) if type(schema) is str else None
    if detected_family is None:
        errors.append(f"info.schema: expected one of {sorted(allowed_schemas)}, got {schema!r}")

    if type(payload.get("schema_version")) is not int or payload.get("schema_version") != 1:
        errors.append(f"info.schema_version: expected integer 1, got {payload.get('schema_version')!r}")

    surfaces, surface_errors = _validate_surfaces(payload.get("surfaces"), "info.surfaces")
    errors.extend(surface_errors)

    raw_caps = payload.get("capabilities")
    capabilities: list[str] = []
    if not isinstance(raw_caps, list):
        errors.append("info.capabilities: must be an array")
    else:
        seen_caps: set[str] = set()
        for cap in raw_caps:
            if type(cap) is not str or not CAPABILITY_RE.fullmatch(cap):
                errors.append(f"info.capabilities: invalid capability {cap!r}")
                continue
            if cap in seen_caps:
                errors.append(f"info.capabilities: duplicate capability {cap!r}")
                continue
            seen_caps.add(cap)
            capabilities.append(cap)
        missing_caps = sorted(REQUIRED_CAPABILITIES - seen_caps)
        if missing_caps:
            errors.append(f"info.capabilities: missing required capabilities {missing_caps}")

    return detected_family, surfaces, capabilities, errors


def validate_launch_payload(
    payload: dict[str, Any],
    family: str,
    expected_sha: str | None,
    expected_port: int | None,
    data_dir: Path,
    expected_surfaces: list[str] | None = None,
) -> list[str]:
    errors: list[str] = []
    allowed_keys = {
        "schema",
        "schema_version",
        "surfaces",
        "source_sha",
        "port",
        "base_url",
        "instance_id",
        "env",
        "writable_paths",
        "resources",
    }
    required_keys = {"schema", "schema_version", "surfaces", "source_sha"}
    extra = sorted(set(payload) - allowed_keys)
    if extra:
        errors.append(f"launch: unexpected keys {extra}")
    missing = sorted(required_keys - set(payload))
    if missing:
        errors.append(f"launch: missing required keys {missing}")

    expected_schema = SCHEMA_FAMILIES[family]["launch"]
    if payload.get("schema") != expected_schema:
        errors.append(f"launch.schema: expected {expected_schema!r}, got {payload.get('schema')!r}")
    if type(payload.get("schema_version")) is not int or payload.get("schema_version") != 1:
        errors.append(f"launch.schema_version: expected integer 1, got {payload.get('schema_version')!r}")

    surfaces, surface_errors = _validate_surfaces(payload.get("surfaces"), "launch.surfaces")
    errors.extend(surface_errors)
    if expected_surfaces is not None and not surface_errors and sorted(surfaces) != sorted(expected_surfaces):
        errors.append(
            f"launch.surfaces: differs from info.surfaces (expected {sorted(expected_surfaces)}, got {sorted(surfaces)})"
        )

    sha = payload.get("source_sha")
    if type(sha) is not str or not SHA_RE.fullmatch(sha):
        errors.append(f"launch.source_sha: invalid hex commit SHA {sha!r}")
    elif expected_sha is not None and sha != expected_sha:
        errors.append(f"launch.source_sha: expected HEAD {expected_sha}, got {sha}")

    needs_port = bool(set(surfaces) & NETWORK_SURFACES)
    has_port = "port" in payload
    has_base_url = "base_url" in payload

    if needs_port:
        if not has_port:
            errors.append("launch.port: required when web or api surface is declared")
        else:
            port = payload["port"]
            if type(port) is not int or not (1 <= port <= 65535):
                errors.append(f"launch.port: expected integer 1..65535, got {port!r}")
            elif expected_port is not None and port != expected_port:
                errors.append(f"launch.port: expected requested port {expected_port}, got {port}")
            if has_base_url:
                base_url = payload["base_url"]
                match = BASE_URL_RE.fullmatch(base_url) if type(base_url) is str else None
                if not match:
                    errors.append(f"launch.base_url: expected loopback http://127.0.0.1:<port>, got {base_url!r}")
                elif type(port) is int and int(match.group(1)) != port:
                    errors.append(f"launch.base_url: port {match.group(1)} does not match launch.port {port}")
    else:
        if has_port:
            errors.append("launch.port: forbidden when neither web nor api surface is declared")
        if has_base_url:
            errors.append("launch.base_url: forbidden when neither web nor api surface is declared")

    if "instance_id" in payload:
        iid = payload["instance_id"]
        if type(iid) is not str or not INSTANCE_ID_RE.fullmatch(iid):
            errors.append(f"launch.instance_id: invalid instance_id {iid!r}")

    if "env" in payload:
        env = payload["env"]
        if not isinstance(env, dict):
            errors.append("launch.env: must be an object")
        else:
            for k, v in env.items():
                if type(k) is not str or not ENV_KEY_RE.fullmatch(k):
                    errors.append(f"launch.env: invalid env key {k!r}")
                if type(v) is not str or "\x00" in v:
                    errors.append(f"launch.env.{k}: value must be a NUL-free string")

    if "writable_paths" in payload:
        wpaths = payload["writable_paths"]
        if not isinstance(wpaths, list):
            errors.append("launch.writable_paths: must be an array")
        else:
            raw_data = data_dir
            resolved_data = data_dir.resolve()
            control_dir = (resolved_data / "control").resolve()
            seen_wp: set[str] = set()
            for item in wpaths:
                if type(item) is not str or not item or "\x00" in item or len(item) > 4096:
                    errors.append(f"launch.writable_paths: invalid path {item!r}")
                    continue
                if item in seen_wp:
                    errors.append(f"launch.writable_paths: duplicate path {item!r}")
                    continue
                seen_wp.add(item)
                candidate = Path(item)
                if ".." in candidate.parts:
                    errors.append(f"launch.writable_paths: parent traversal is forbidden: {item!r}")
                    continue
                if candidate.is_absolute():
                    rel_inside: Path | None = None
                    for base in (resolved_data, raw_data):
                        try:
                            rel_inside = candidate.relative_to(base)
                            break
                        except ValueError:
                            continue
                    if rel_inside is None:
                        errors.append(f"launch.writable_paths: escapes --data-dir: {item!r}")
                        continue
                else:
                    rel_inside = candidate
                if _has_symlink_component(resolved_data, rel_inside):
                    errors.append(f"launch.writable_paths: symlink component is forbidden: {item!r}")
                    continue
                resolved = (resolved_data / rel_inside).resolve()
                if not _is_within(resolved, resolved_data):
                    errors.append(f"launch.writable_paths: escapes --data-dir: {item!r}")
                elif (
                    resolved == control_dir
                    or _is_within(resolved, control_dir)
                    or _is_within(control_dir, resolved)
                ):
                    errors.append(f"launch.writable_paths: overlaps reserved control namespace: {item!r}")

    if "resources" in payload:
        resources = payload["resources"]
        if not isinstance(resources, list):
            errors.append("launch.resources: must be an array")
        else:
            seen_res: set[tuple[str, str, str]] = set()
            for idx, res in enumerate(resources):
                if not isinstance(res, dict):
                    errors.append(f"launch.resources[{idx}]: must be an object")
                    continue
                if set(res) != {"kind", "runtime", "id"}:
                    errors.append(f"launch.resources[{idx}]: expected exact keys kind, runtime, id")
                    continue
                if res["kind"] != "container":
                    errors.append(f"launch.resources[{idx}].kind: expected 'container'")
                if res["runtime"] not in {"podman", "docker"}:
                    errors.append(f"launch.resources[{idx}].runtime: expected 'podman' or 'docker'")
                if type(res["id"]) is not str or not CONTAINER_ID_RE.fullmatch(res["id"]):
                    errors.append(f"launch.resources[{idx}].id: invalid container id {res['id']!r}")
                key = (str(res["kind"]), str(res["runtime"]), str(res["id"]))
                if key in seen_res:
                    errors.append(f"launch.resources[{idx}]: duplicate resource {key}")
                seen_res.add(key)

    return errors


def validate_doctor_payload(
    payload: dict[str, Any],
    family: str,
    expect_ok: bool,
    returncode: int,
    expected_sha: str | None = None,
    expected_port: int | None = None,
    expected_instance_id: str | None = None,
) -> list[str]:
    errors: list[str] = []
    allowed_keys = {"schema", "schema_version", "ok", "source_sha", "port", "instance_id", "checks"}
    required_keys = {"schema", "schema_version", "ok", "source_sha"}
    extra = sorted(set(payload) - allowed_keys)
    if extra:
        errors.append(f"doctor: unexpected keys {extra}")
    missing = sorted(required_keys - set(payload))
    if missing:
        errors.append(f"doctor: missing required keys {missing}")

    expected_schema = SCHEMA_FAMILIES[family]["doctor"]
    if payload.get("schema") != expected_schema:
        errors.append(f"doctor.schema: expected {expected_schema!r}, got {payload.get('schema')!r}")
    if type(payload.get("schema_version")) is not int or payload.get("schema_version") != 1:
        errors.append(f"doctor.schema_version: expected integer 1, got {payload.get('schema_version')!r}")

    ok_val = payload.get("ok")
    if type(ok_val) is not bool:
        errors.append(f"doctor.ok: expected boolean, got {ok_val!r}")
    else:
        if ok_val != expect_ok:
            errors.append(f"doctor.ok: expected {expect_ok}, got {ok_val}")
        if ok_val and returncode != 0:
            errors.append(f"doctor: ok=true requires exit 0, got exit {returncode}")
        if not ok_val and returncode == 0:
            errors.append("doctor: ok=false requires non-zero exit code, got exit 0")

    sha = payload.get("source_sha")
    if type(sha) is not str or not SHA_RE.fullmatch(sha):
        errors.append(f"doctor.source_sha: invalid hex commit SHA {sha!r}")
    elif expect_ok and expected_sha is not None and sha != expected_sha:
        errors.append(f"doctor.source_sha: expected HEAD {expected_sha}, got {sha}")

    if "port" in payload:
        port = payload["port"]
        if type(port) is not int or not (1 <= port <= 65535):
            errors.append(f"doctor.port: expected integer 1..65535, got {port!r}")
        elif expect_ok and expected_port is not None and port != expected_port:
            errors.append(f"doctor.port: expected {expected_port}, got {port}")

    if "instance_id" in payload:
        iid = payload["instance_id"]
        if type(iid) is not str or not INSTANCE_ID_RE.fullmatch(iid):
            errors.append(f"doctor.instance_id: invalid instance_id {iid!r}")
        elif expect_ok and expected_instance_id is not None and iid != expected_instance_id:
            errors.append(f"doctor.instance_id: expected {expected_instance_id!r}, got {iid!r}")
    elif expect_ok and expected_instance_id is not None:
        errors.append(
            f"doctor.instance_id: required (expected {expected_instance_id!r}) because launch emitted instance_id"
        )

    if "checks" in payload:
        checks = payload["checks"]
        if not isinstance(checks, list):
            errors.append("doctor.checks: must be an array")
        else:
            for idx, item in enumerate(checks):
                if not isinstance(item, dict):
                    errors.append(f"doctor.checks[{idx}]: must be an object")
                    continue
                extra_c = sorted(set(item) - {"name", "ok", "message"})
                if extra_c:
                    errors.append(f"doctor.checks[{idx}]: unexpected keys {extra_c}")
                if type(item.get("name")) is not str or not item.get("name"):
                    errors.append(f"doctor.checks[{idx}].name: must be a non-empty string")
                if type(item.get("ok")) is not bool:
                    errors.append(f"doctor.checks[{idx}].ok: must be a boolean")
                if "message" in item and type(item["message"]) is not str:
                    errors.append(f"doctor.checks[{idx}].message: must be a string")

    return errors


def _allocate_loopback_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def _tcp_port_open(port: int, timeout: float = 1.0) -> bool:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=timeout):
            return True
    except OSError:
        return False


def _run_adapter(
    run_path: Path,
    args: list[str],
    cwd: Path,
    env: dict[str, str],
    timeout: float,
) -> tuple[int, str, str, bool]:
    try:
        proc = subprocess.run(
            [str(run_path), *args],
            cwd=str(cwd),
            env=env,
            stdin=subprocess.DEVNULL,
            text=True,
            capture_output=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, proc.stdout, proc.stderr, False
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
        err = exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
        return -1, out, err, True
    except OSError as exc:
        return -1, "", str(exc), False


def run_doctor(
    repo: Path,
    verify_dir_arg: str | None = None,
    schema_family_arg: str = "auto",
    live: bool = False,
    requested_port: int | None = None,
    launch_timeout: float = 120.0,
) -> dict[str, Any]:
    repo = repo.resolve()
    checks: list[dict[str, Any]] = []
    detected_surfaces = _detect_surfaces(repo)

    def record(name: str, ok: bool, message: str) -> None:
        checks.append({"name": name, "ok": ok, "message": message})

    result: dict[str, Any] = {
        "schema": "agent-verify-doctor",
        "schema_version": 1,
        "ok": False,
        "repo": str(repo),
        "verify_dir": None,
        "schema_family": None,
        "detected_surfaces": detected_surfaces,
        "surfaces": [],
        "capabilities": [],
        "live": live,
        "checks": checks,
    }

    if not repo.is_dir():
        record("repo_exists", False, f"Repository path does not exist or is not a directory: {repo}")
        return result

    # 1. Resolve verification directory (standalone .verify/ or Hive .hive/verify/)
    effective_family_policy = schema_family_arg
    if verify_dir_arg is not None:
        raw_posix = PurePosixPath(verify_dir_arg)
        if raw_posix.is_absolute() or ".." in raw_posix.parts or not verify_dir_arg.strip():
            record("verify_dir_containment", False, f"--verify-dir must be a repo-relative path without '..': {verify_dir_arg!r}")
            return result
        rel_verify = Path(verify_dir_arg)
        if _has_symlink_component(repo, rel_verify):
            record("verify_dir_containment", False, f"Verification directory has symlink ancestry: {verify_dir_arg}")
            return result
        verify_dir = (repo / rel_verify).resolve()
        if not _is_within(verify_dir, repo):
            record("verify_dir_containment", False, f"Verification directory escapes repository root: {verify_dir_arg}")
            return result
        if verify_dir == repo:
            record(
                "verify_dir_containment",
                False,
                "--verify-dir must be a dedicated subdirectory beneath the repository root, not '.'",
            )
            return result
        if not verify_dir.is_dir():
            record("verify_dir_discovery", False, f"Verification directory does not exist: {verify_dir_arg}")
            return result
        if rel_verify.as_posix().rstrip("/") == ".hive/verify" and effective_family_policy == "auto":
            effective_family_policy = "hive"
        result["verify_dir"] = rel_verify.as_posix().rstrip("/")
        record("verify_dir_discovery", True, f"Using explicit verification directory {result['verify_dir']}")
    else:
        standalone_rel = Path(".verify")
        hive_rel = Path(".hive/verify")
        has_standalone = (repo / standalone_rel).exists() or (repo / standalone_rel).is_symlink()
        has_hive = (repo / hive_rel).exists() or (repo / hive_rel).is_symlink()
        if has_standalone and has_hive:
            record(
                "verify_dir_discovery",
                False,
                "Both .verify/ and .hive/verify/ exist; pass --verify-dir explicitly to select one",
            )
            return result
        if not has_standalone and not has_hive:
            hint = f" (detected surfaces: {', '.join(detected_surfaces)})" if detected_surfaces else ""
            record(
                "verify_dir_discovery",
                False,
                f"Neither .verify/ nor .hive/verify/ exists in {repo}{hint}",
            )
            return result
        rel_verify = standalone_rel if has_standalone else hive_rel
        if _has_symlink_component(repo, rel_verify):
            record("verify_dir_containment", False, f"Verification directory has symlink ancestry: {rel_verify.as_posix()}")
            return result
        verify_dir = (repo / rel_verify).resolve()
        if not verify_dir.is_dir():
            record("verify_dir_discovery", False, f"Verification path is not a directory: {rel_verify.as_posix()}")
            return result
        if rel_verify == hive_rel and effective_family_policy == "auto":
            effective_family_policy = "hive"
        result["verify_dir"] = rel_verify.as_posix()
        record("verify_dir_discovery", True, f"Detected verification directory {result['verify_dir']}")

    # 2. Validate run executable hygiene
    rel_run = Path(result["verify_dir"]) / "run"
    run_path = repo / rel_run
    if _has_symlink_component(repo, rel_run) or run_path.is_symlink():
        record("adapter_executable", False, f"Adapter {rel_run.as_posix()} must not be a symlink")
        return result
    if not run_path.exists():
        record("adapter_executable", False, f"Missing executable adapter {rel_run.as_posix()}")
        return result
    st = os.lstat(run_path)
    if not stat.S_ISREG(st.st_mode):
        record("adapter_executable", False, f"Adapter {rel_run.as_posix()} is not a regular file")
        return result
    if st.st_mode & stat.S_IWOTH:
        record("adapter_executable", False, f"Adapter {rel_run.as_posix()} must not be world-writable")
        return result
    if hasattr(os, "geteuid") and st.st_uid != os.geteuid():
        record("adapter_executable", False, f"Adapter {rel_run.as_posix()} owner uid {st.st_uid} != current uid {os.geteuid()}")
        return result
    if not os.access(run_path, os.X_OK):
        record("adapter_executable", False, f"Adapter {rel_run.as_posix()} is not executable (chmod +x)")
        return result
    record("adapter_executable", True, f"{rel_run.as_posix()} is a safe regular executable")

    # 2b. Verify every entry inside verify_dir is a regular file or directory (no symlinks/FIFOs/devices)
    tree_errors: list[str] = []
    for root_str, dirnames, filenames in os.walk(verify_dir, followlinks=False):
        root_p = Path(root_str)
        kept_dirs: list[str] = []
        for name in sorted(dirnames):
            entry = root_p / name
            try:
                est = os.lstat(entry)
            except OSError as exc:
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: cannot lstat ({exc})")
                continue
            if stat.S_ISLNK(est.st_mode):
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: symlink directory is not allowed")
            elif not stat.S_ISDIR(est.st_mode):
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: non-directory entry is not allowed")
            else:
                kept_dirs.append(name)
        dirnames[:] = kept_dirs
        for name in sorted(filenames):
            entry = root_p / name
            try:
                est = os.lstat(entry)
            except OSError as exc:
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: cannot lstat ({exc})")
                continue
            if stat.S_ISLNK(est.st_mode):
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: symlink file is not allowed")
            elif not stat.S_ISREG(est.st_mode):
                tree_errors.append(f"{entry.relative_to(repo).as_posix()}: non-regular file is not allowed")
    record(
        "verify_dir_tree_hygiene",
        not tree_errors,
        f"All entries inside {result['verify_dir']} are regular files or directories"
        if not tree_errors
        else "; ".join(tree_errors),
    )

    # 3. Validate cold-agent docs, journey files, internal links, and stub markers
    skill_path = verify_dir / "SKILL.md"
    features_dir = verify_dir / "features"
    features_readme = features_dir / "README.md"
    doc_errors: list[str] = []
    md_files: list[Path] = []

    if skill_path.is_symlink() or not skill_path.is_file():
        doc_errors.append(f"missing regular file {result['verify_dir']}/SKILL.md")
    else:
        md_files.append(skill_path)
        fm, body = _parse_frontmatter(skill_path.read_text(encoding="utf-8", errors="replace"))
        if not fm.get("name") or not fm.get("description"):
            doc_errors.append(f"{result['verify_dir']}/SKILL.md must declare YAML frontmatter with name and description")
        if not body:
            doc_errors.append(f"{result['verify_dir']}/SKILL.md body is empty")

    if features_dir.is_symlink() or not features_dir.is_dir():
        doc_errors.append(f"missing directory {result['verify_dir']}/features")
    else:
        if features_readme.is_symlink() or not features_readme.is_file():
            doc_errors.append(f"missing regular file {result['verify_dir']}/features/README.md")
        else:
            md_files.append(features_readme)
            if not features_readme.read_text(encoding="utf-8", errors="replace").strip():
                doc_errors.append(f"{result['verify_dir']}/features/README.md is empty")

        journeys = sorted(
            p for p in features_dir.glob("*.md") if p.name != "README.md"
        )
        if not journeys:
            doc_errors.append(f"at least one user-POV journey file is required under {result['verify_dir']}/features/*.md")
        for journey in journeys:
            if journey.is_symlink() or not journey.is_file():
                doc_errors.append(f"journey file must be a regular non-symlink file: {journey.relative_to(repo).as_posix()}")
                continue
            md_files.append(journey)
            if not journey.read_text(encoding="utf-8", errors="replace").strip():
                doc_errors.append(f"journey file is empty: {journey.relative_to(repo).as_posix()}")

    record(
        "documentation_files",
        not doc_errors,
        "Required SKILL.md, features/README.md, and journey guides are present"
        if not doc_errors
        else "; ".join(doc_errors),
    )

    # Check internal markdown links strictly stay inside verify_dir and resolve
    link_errors: list[str] = []
    for md_path in md_files:
        prose = _strip_fenced_code(md_path.read_text(encoding="utf-8", errors="replace"))
        for raw_target in MARKDOWN_LINK_RE.findall(prose):
            target = raw_target.strip().split(maxsplit=1)[0].strip("<>")
            if not target or target.startswith(("#", "http:", "https:", "mailto:", "data:")):
                continue
            target = unquote(target.split("#", 1)[0])
            if not target or any(marker in target for marker in ("<", ">", "$", "*")):
                continue
            resolved = (md_path.parent / target).resolve()
            if not _is_within(resolved, verify_dir):
                link_errors.append(f"{md_path.relative_to(repo).as_posix()}: link escapes {result['verify_dir']}: {raw_target}")
            elif not resolved.exists():
                link_errors.append(f"{md_path.relative_to(repo).as_posix()}: missing link target: {raw_target}")
    record(
        "documentation_links",
        not link_errors,
        "All internal verification doc links resolve cleanly" if not link_errors else "; ".join(link_errors),
    )

    # Stub/placeholder scan on docs and run adapter
    stub_hits: list[str] = []
    for candidate in [*md_files, run_path]:
        text = candidate.read_text(encoding="utf-8", errors="replace")
        for pattern, label in STUB_PATTERNS:
            if pattern.search(text):
                stub_hits.append(f"{candidate.relative_to(repo).as_posix()}: {label}")
    record(
        "stub_detector",
        not stub_hits,
        "No obvious stub or placeholder markers found" if not stub_hits else "; ".join(stub_hits),
    )

    # 4. Read-only info --json probe + checkout immutability check
    with tempfile.TemporaryDirectory(prefix="agent-verify-doctor-") as temp_str:
        temp_root = Path(temp_str)
        probe_tmp = temp_root / "tmp"
        probe_tmp.mkdir(mode=0o700)
        run_id = f"verify-{uuid.uuid4().hex[:12]}"
        env = _sanitized_env(probe_tmp, run_id)

        before_info = _snapshot_checkout(repo, verify_dir)
        rc, out, err, timed_out = _run_adapter(run_path, ["info", "--json"], repo, env, timeout=15.0)
        after_info = _snapshot_checkout(repo, verify_dir)

        record(
            "info_checkout_immutable",
            before_info == after_info,
            "info --json left repository checkout untouched"
            if before_info == after_info
            else "info --json mutated the repository checkout",
        )

        if timed_out:
            record("info_contract", False, "info --json timed out after 15s")
            return result
        if rc != 0:
            detail = err.strip().splitlines()[-1] if err.strip() else f"exit {rc}"
            record("info_contract", False, f"info --json exited {rc}: {detail}")
            return result

        info_payload, parse_err = _parse_single_json(out)
        if parse_err or info_payload is None:
            record("info_contract", False, f"info --json: {parse_err}")
            return result

        detected_family, surfaces, capabilities, info_errors = validate_info_payload(
            info_payload, effective_family_policy
        )
        result["schema_family"] = detected_family
        result["surfaces"] = surfaces
        result["capabilities"] = capabilities
        record(
            "info_contract",
            not info_errors,
            f"Valid {info_payload.get('schema')} v1 (surfaces={surfaces}, capabilities={capabilities})"
            if not info_errors
            else "; ".join(info_errors),
        )

        # 5. Optional --live end-to-end lifecycle verification
        if live and not info_errors and detected_family is not None:
            head_sha = _git_head_sha(repo)
            needs_port = bool(set(surfaces) & NETWORK_SURFACES)
            if requested_port is not None and not needs_port:
                record(
                    "live_port_config",
                    False,
                    f"--port {requested_port} cannot be passed for non-network surfaces {surfaces} (launch forbids port)",
                )
            else:
                port = requested_port if requested_port is not None else (_allocate_loopback_port() if needs_port else None)
                port_args = ["--port", str(port)] if port is not None else []

                empty_dir = temp_root / "empty-data"
                empty_dir.mkdir(mode=0o700)
                data_dir = temp_root / "live-data"
                data_dir.mkdir(mode=0o700)
                evidence_dir = temp_root / "evidence"
                evidence_dir.mkdir(mode=0o700)
                sentinel_path = evidence_dir / "proof-sentinel.txt"
                sentinel_bytes = f"agent-verify-evidence-sentinel-{run_id}\n".encode("utf-8")
                sentinel_path.write_bytes(sentinel_bytes)

                before_live = _snapshot_checkout(repo, verify_dir)
                launched = False
                launch_payload: dict[str, Any] | None = None

                try:
                    # 5a. Negative empty-dir doctor probe (catches fake always-ok stubs)
                    neg_rc, neg_out, neg_err, neg_to = _run_adapter(
                        run_path, ["doctor", "--data-dir", str(empty_dir), *port_args, "--json"], repo, env, timeout=30.0
                    )
                    if neg_to:
                        record("live_negative_doctor", False, "empty-dir doctor timed out after 30s")
                    else:
                        neg_payload, neg_parse_err = _parse_single_json(neg_out)
                        if neg_parse_err or neg_payload is None:
                            record(
                                "live_negative_doctor",
                                False,
                                f"empty-dir doctor did not emit valid JSON (exit {neg_rc}): {neg_parse_err}",
                            )
                        else:
                            neg_errs = validate_doctor_payload(
                                neg_payload, detected_family, expect_ok=False, returncode=neg_rc
                            )
                            record(
                                "live_negative_doctor",
                                not neg_errs,
                                "Empty-dir doctor failed closed with ok=false as required"
                                if not neg_errs
                                else "; ".join(neg_errs),
                            )

                    # 5b. Launch
                    launch_rc, launch_out, launch_err, launch_to = _run_adapter(
                        run_path, ["launch", "--data-dir", str(data_dir), *port_args], repo, env, timeout=launch_timeout
                    )
                    launched = True
                    launch_ok = False
                    if launch_to:
                        record("live_launch", False, f"launch timed out after {launch_timeout:.0f}s")
                    elif launch_rc != 0:
                        detail = launch_err.strip().splitlines()[-1] if launch_err.strip() else f"exit {launch_rc}"
                        record("live_launch", False, f"launch exited {launch_rc}: {detail}")
                    else:
                        launch_payload, l_parse_err = _parse_single_json(launch_out)
                        if l_parse_err or launch_payload is None:
                            record("live_launch", False, f"launch: {l_parse_err}")
                        else:
                            l_errs = validate_launch_payload(
                                launch_payload,
                                detected_family,
                                head_sha,
                                port,
                                data_dir,
                                expected_surfaces=surfaces,
                            )
                            launch_ok = not l_errs
                            record(
                                "live_launch",
                                launch_ok,
                                f"Valid {launch_payload.get('schema')} v1 receipt (source_sha={launch_payload.get('source_sha')})"
                                if launch_ok
                                else "; ".join(l_errs),
                            )

                    # 5c. Loopback listener proof for network surfaces + positive doctor
                    if launch_payload is not None and launch_ok:
                        if needs_port and port is not None:
                            listening = _tcp_port_open(port, timeout=1.0)
                            record(
                                "live_port_listening",
                                listening,
                                f"Verified loopback listener accepting connections on 127.0.0.1:{port}"
                                if listening
                                else f"No loopback listener accepting connections on 127.0.0.1:{port} after launch",
                            )

                        pos_rc, pos_out, pos_err, pos_to = _run_adapter(
                            run_path, ["doctor", "--data-dir", str(data_dir), *port_args, "--json"], repo, env, timeout=30.0
                        )
                        if pos_to:
                            record("live_positive_doctor", False, "post-launch doctor timed out after 30s")
                        else:
                            pos_payload, pos_parse_err = _parse_single_json(pos_out)
                            if pos_parse_err or pos_payload is None:
                                record(
                                    "live_positive_doctor",
                                    False,
                                    f"post-launch doctor did not emit valid JSON (exit {pos_rc}): {pos_parse_err}",
                                )
                            else:
                                pos_errs = validate_doctor_payload(
                                    pos_payload,
                                    detected_family,
                                    expect_ok=True,
                                    returncode=pos_rc,
                                    expected_sha=head_sha or launch_payload.get("source_sha"),
                                    expected_port=launch_payload.get("port"),
                                    expected_instance_id=launch_payload.get("instance_id"),
                                )
                                record(
                                    "live_positive_doctor",
                                    not pos_errs,
                                    "Post-launch doctor reported ok=true with matching source_sha"
                                    if not pos_errs
                                    else "; ".join(pos_errs),
                                )
                finally:
                    if launched:
                        c1_rc, _, c1_err, c1_to = _run_adapter(
                            run_path, ["cleanup", "--data-dir", str(data_dir)], repo, env, timeout=30.0
                        )
                        c2_rc, _, c2_err, c2_to = _run_adapter(
                            run_path, ["cleanup", "--data-dir", str(data_dir)], repo, env, timeout=30.0
                        )
                        cleanup_errs: list[str] = []
                        if c1_to or c1_rc != 0:
                            cleanup_errs.append(f"first cleanup failed (exit {c1_rc}): {c1_err.strip()}")
                        if c2_to or c2_rc != 0:
                            cleanup_errs.append(f"second (idempotency) cleanup failed (exit {c2_rc}): {c2_err.strip()}")
                        record(
                            "live_cleanup_idempotent",
                            not cleanup_errs,
                            "cleanup succeeded and proved idempotent across two runs"
                            if not cleanup_errs
                            else "; ".join(cleanup_errs),
                        )

                        if needs_port and port is not None:
                            closed = not _tcp_port_open(port, timeout=0.5)
                            record(
                                "live_port_closed",
                                closed,
                                f"Confirmed 127.0.0.1:{port} is closed after cleanup"
                                if closed
                                else f"Loopback listener on 127.0.0.1:{port} is still accepting connections after cleanup",
                            )

                        survived = sentinel_path.is_file() and sentinel_path.read_bytes() == sentinel_bytes
                        record(
                            "live_evidence_survival",
                            survived,
                            "Sibling evidence outside --data-dir survived cleanup intact"
                            if survived
                            else "cleanup deleted or modified sibling evidence outside --data-dir",
                        )

                        # Confirm post-cleanup doctor fails closed
                        post_rc, post_out, _, post_to = _run_adapter(
                            run_path, ["doctor", "--data-dir", str(data_dir), *port_args, "--json"], repo, env, timeout=30.0
                        )
                        if post_to:
                            record("live_post_cleanup_doctor", False, "post-cleanup doctor timed out after 30s")
                        else:
                            post_payload, post_parse_err = _parse_single_json(post_out)
                            if post_parse_err or post_payload is None:
                                record(
                                    "live_post_cleanup_doctor",
                                    False,
                                    f"post-cleanup doctor did not emit valid JSON (exit {post_rc}): {post_parse_err}",
                                )
                            else:
                                post_errs = validate_doctor_payload(
                                    post_payload, detected_family, expect_ok=False, returncode=post_rc
                                )
                                record(
                                    "live_post_cleanup_doctor",
                                    not post_errs,
                                    "Post-cleanup doctor reported ok=false confirming teardown"
                                    if not post_errs
                                    else "; ".join(post_errs),
                                )

                after_live = _snapshot_checkout(repo, verify_dir)
                record(
                    "live_checkout_immutable",
                    before_live == after_live,
                    "Live lifecycle run left repository checkout untouched"
                    if before_live == after_live
                    else "Live lifecycle run mutated the repository checkout",
                )

    result["ok"] = all(check["ok"] for check in checks) and bool(checks)
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate a project-owned .verify/ or .hive/verify/ verification contract."
    )
    parser.add_argument("--repo", type=Path, default=Path("."), help="Target repository root (default: .)")
    parser.add_argument(
        "--verify-dir",
        default=None,
        help="Explicit repo-relative verification directory (auto-detects .verify or .hive/verify if omitted)",
    )
    parser.add_argument(
        "--schema-family",
        choices=("auto", "verify", "hive"),
        default="auto",
        help="Expected v1 schema family (default: auto)",
    )
    parser.add_argument(
        "--live",
        action="store_true",
        help="Execute disposable lifecycle smoke (negative doctor -> launch -> positive doctor -> cleanup -> evidence survival)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=None,
        help="Explicit loopback port for --live runs (allocates an ephemeral port by default when web/api declared)",
    )
    parser.add_argument(
        "--launch-timeout",
        type=float,
        default=120.0,
        help="Timeout in seconds for --live launch (default: 120)",
    )
    parser.add_argument("--json", action="store_true", help="Emit structured JSON report to stdout")
    args = parser.parse_args(argv)

    if args.port is not None and not (1 <= args.port <= 65535):
        print("error: --port must be between 1 and 65535", file=sys.stderr)
        return 2
    if args.launch_timeout <= 0:
        print("error: --launch-timeout must be positive", file=sys.stderr)
        return 2

    report = run_doctor(
        repo=args.repo,
        verify_dir_arg=args.verify_dir,
        schema_family_arg=args.schema_family,
        live=args.live,
        requested_port=args.port,
        launch_timeout=args.launch_timeout,
    )

    if args.json:
        print(json.dumps(report, indent=2, sort_keys=False))
    else:
        status = "PASS" if report["ok"] else "FAIL"
        print(f"agent-verify doctor: {status} ({report['verify_dir'] or 'unconfigured'})")
        for check in report["checks"]:
            mark = "OK" if check["ok"] else "FAIL"
            print(f"  [{mark}] {check['name']}: {check['message']}")
        if report["detected_surfaces"]:
            print(f"  detected_surfaces: {', '.join(report['detected_surfaces'])}")

    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
