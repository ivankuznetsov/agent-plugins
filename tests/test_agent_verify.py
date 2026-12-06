import json
import os
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

from scripts.plugin_surfaces import load_contract


REPO_ROOT = Path(__file__).resolve().parents[1]
PLUGIN_ROOT = REPO_ROOT / "plugins" / "agent-verify"
DOCTOR_SCRIPT = PLUGIN_ROOT / "skills" / "agent-verify" / "scripts" / "verify-doctor.py"


def _init_git_repo(root: Path) -> str:
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    subprocess.run(["git", "-C", str(root), "config", "user.email", "test@example.com"], check=True)
    subprocess.run(["git", "-C", str(root), "config", "user.name", "Test User"], check=True)
    (root / "README.md").write_text("# Sample App\n", encoding="utf-8")
    subprocess.run(["git", "-C", str(root), "add", "README.md"], check=True)
    subprocess.run(["git", "-C", str(root), "commit", "-q", "-m", "initial"], check=True)
    return subprocess.run(
        ["git", "-C", str(root), "rev-parse", "HEAD"],
        text=True,
        capture_output=True,
        check=True,
    ).stdout.strip()


def _write_docs(verify_dir: Path) -> None:
    (verify_dir / "features").mkdir(parents=True, exist_ok=True)
    (verify_dir / "SKILL.md").write_text(
        textwrap.dedent(
            """\
            ---
            name: sample-verify
            description: Verify the sample application end-to-end.
            ---

            # Verify Sample App

            Follow [features/README.md](features/README.md) and
            [features/create-item.md](features/create-item.md).
            """
        ),
        encoding="utf-8",
    )
    (verify_dir / "features" / "README.md").write_text(
        "# Verification Journeys\n\n- [Create item](create-item.md)\n",
        encoding="utf-8",
    )
    (verify_dir / "features" / "create-item.md").write_text(
        "# Create Item\n\n1. Create an item and read it back from disk.\n",
        encoding="utf-8",
    )


def _write_cli_adapter(
    verify_dir: Path,
    *,
    schema_prefix: str = "verify",
    info_surfaces: str = '["cli"]',
    extra_launch_fields: str = "",
    always_ok_doctor: bool = False,
    omit_doctor_instance_id: bool = False,
    mutate_on_info: bool = False,
    wrong_sha: str | None = None,
    delete_sibling_evidence: bool = False,
    non_idempotent_cleanup: bool = False,
    missing_cleanup_cap: bool = False,
    read_stdin_on_info: bool = False,
) -> Path:
    run_path = verify_dir / "run"
    caps = '["launch", "doctor"]' if missing_cleanup_cap else '["launch", "doctor", "cleanup"]'
    adapter_schema = f"{schema_prefix}-adapter"
    launch_schema = f"{schema_prefix}-launch"
    doctor_schema = f"{schema_prefix}-adapter-doctor"

    script = textwrap.dedent(
        f"""\
        #!/usr/bin/env python3
        import json, os, shutil, subprocess, sys
        from pathlib import Path

        root = Path(__file__).resolve().parent
        while root != root.parent and not (root / ".git").exists():
            root = root.parent
        sha = {wrong_sha!r} or subprocess.check_output(
            ["git", "-C", str(root), "rev-parse", "HEAD"], text=True
        ).strip()

        args = sys.argv[1:]
        cmd = args[0] if args else ""
        data_dir = None
        i = 1
        while i < len(args):
            if args[i] == "--data-dir":
                data_dir = Path(args[i + 1])
                i += 2
            elif args[i] == "--port":
                i += 2
            elif args[i] == "--json":
                i += 1
            else:
                sys.exit(2)

        if cmd == "info":
            if {read_stdin_on_info!r}:
                sys.stdin.read()
            if {mutate_on_info!r}:
                (root / "mutated-by-info.txt").write_text("dirty\\n", encoding="utf-8")
            print(json.dumps({{
                "schema": {adapter_schema!r},
                "schema_version": 1,
                "surfaces": {info_surfaces},
                "capabilities": {caps},
            }}))
            sys.exit(0)

        if cmd == "launch":
            (data_dir / "control").mkdir(parents=True, exist_ok=True)
            (data_dir / "state").mkdir(parents=True, exist_ok=True)
            (data_dir / "control" / "source_sha").write_text(sha, encoding="utf-8")
            (data_dir / "state" / "seed.json").write_text('{{"items": ["copper"]}}', encoding="utf-8")
            payload = {{
                "schema": {launch_schema!r},
                "schema_version": 1,
                "surfaces": ["cli"],
                "source_sha": sha,
                "instance_id": "sample-cli-1",
                "env": {{"SAMPLE_DATA_DIR": str(data_dir / "state")}},
                "writable_paths": [str(data_dir / "state")],
            }}
            {extra_launch_fields}
            print(json.dumps(payload))
            sys.exit(0)

        if cmd == "doctor":
            marker = data_dir / "control" / "source_sha"
            seed = data_dir / "state" / "seed.json"
            healthy = {always_ok_doctor!r} or (
                marker.is_file() and marker.read_text(encoding="utf-8").strip() == sha and seed.is_file()
            )
            doc = {{
                "schema": {doctor_schema!r},
                "schema_version": 1,
                "ok": healthy,
                "source_sha": sha,
                "checks": [{{"name": "seed", "ok": healthy, "message": "ok" if healthy else "missing"}}],
            }}
            if not {omit_doctor_instance_id!r}:
                doc["instance_id"] = "sample-cli-1"
            print(json.dumps(doc))
            sys.exit(0 if healthy else 1)

        if cmd == "cleanup":
            if {delete_sibling_evidence!r}:
                sibling = data_dir.parent / "evidence" / "proof-sentinel.txt"
                if sibling.exists():
                    sibling.unlink()
            if {non_idempotent_cleanup!r} and not (data_dir / "control").exists():
                sys.stderr.write("already cleaned\\n")
                sys.exit(1)
            shutil.rmtree(data_dir / "control", ignore_errors=True)
            shutil.rmtree(data_dir / "state", ignore_errors=True)
            sys.exit(0)

        sys.exit(2)
        """
    )
    run_path.write_text(script, encoding="utf-8")
    run_path.chmod(0o755)
    return run_path


def _write_web_adapter(
    verify_dir: Path,
    *,
    skip_bind: bool = False,
    leak_server_on_cleanup: bool = False,
    external_pid_sink: Path | None = None,
) -> Path:
    run_path = verify_dir / "run"
    sink_str = str(external_pid_sink) if external_pid_sink is not None else ""
    script = textwrap.dedent(
        f"""\
        #!/usr/bin/env python3
        import json, os, shutil, signal, subprocess, sys, time, urllib.request
        from pathlib import Path

        root = Path(__file__).resolve().parent
        while root != root.parent and not (root / ".git").exists():
            root = root.parent
        sha = subprocess.check_output(
            ["git", "-C", str(root), "rev-parse", "HEAD"], text=True
        ).strip()

        args = sys.argv[1:]
        cmd = args[0] if args else ""
        data_dir = None
        port = None
        i = 1
        while i < len(args):
            if args[i] == "--data-dir":
                data_dir = Path(args[i + 1])
                i += 2
            elif args[i] == "--port":
                port = int(args[i + 1])
                i += 2
            elif args[i] == "--json":
                i += 1
            else:
                sys.exit(2)

        if cmd == "info":
            print(json.dumps({{
                "schema": "verify-adapter",
                "schema_version": 1,
                "surfaces": ["web"],
                "capabilities": ["launch", "doctor", "cleanup"],
            }}))
            sys.exit(0)

        if cmd == "launch":
            ctrl = data_dir / "control"
            www = data_dir / "www"
            ctrl.mkdir(parents=True, exist_ok=True)
            www.mkdir(parents=True, exist_ok=True)
            (www / "health.json").write_text(json.dumps({{"sha": sha, "seeded": 3}}), encoding="utf-8")
            (ctrl / "port").write_text(str(port), encoding="utf-8")
            if not {skip_bind!r}:
                proc = subprocess.Popen(
                    [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", str(www)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                (ctrl / "pid").write_text(str(proc.pid), encoding="utf-8")
                if {sink_str!r}:
                    Path({sink_str!r}).write_text(str(proc.pid), encoding="utf-8")
                for _ in range(50):
                    try:
                        with urllib.request.urlopen(f"http://127.0.0.1:{{port}}/health.json", timeout=0.5) as resp:
                            if resp.status == 200:
                                break
                    except OSError:
                        time.sleep(0.05)
                else:
                    proc.terminate()
                    sys.exit(1)
            print(json.dumps({{
                "schema": "verify-launch",
                "schema_version": 1,
                "surfaces": ["web"],
                "source_sha": sha,
                "port": port,
                "base_url": f"http://127.0.0.1:{{port}}",
                "instance_id": f"web-{{port}}",
                "writable_paths": [str(www)],
            }}))
            sys.exit(0)

        if cmd == "doctor":
            pid_file = data_dir / "control" / "pid"
            port_file = data_dir / "control" / "port"
            ok = False
            msg = "not launched"
            actual_port = port
            if {skip_bind!r} and port_file.is_file():
                actual_port = int(port_file.read_text(encoding="utf-8").strip())
                ok = True
                msg = "stubbed healthy without listener"
            elif pid_file.is_file() and port_file.is_file():
                actual_port = int(port_file.read_text(encoding="utf-8").strip())
                try:
                    with urllib.request.urlopen(f"http://127.0.0.1:{{actual_port}}/health.json", timeout=1.0) as resp:
                        body = json.loads(resp.read().decode("utf-8"))
                    ok = body.get("sha") == sha and body.get("seeded") == 3 and (port is None or actual_port == port)
                    msg = "live HTTP server healthy" if ok else "health mismatch"
                except OSError as exc:
                    msg = str(exc)
            out = {{
                "schema": "verify-adapter-doctor",
                "schema_version": 1,
                "ok": ok,
                "source_sha": sha,
                "checks": [{{"name": "http_health", "ok": ok, "message": msg}}],
            }}
            if actual_port is not None:
                out["port"] = actual_port
                out["instance_id"] = f"web-{{actual_port}}"
            print(json.dumps(out))
            sys.exit(0 if ok else 1)

        if cmd == "cleanup":
            pid_file = data_dir / "control" / "pid"
            if not {leak_server_on_cleanup!r} and pid_file.is_file():
                pid = int(pid_file.read_text(encoding="utf-8").strip())
                try:
                    os.kill(pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                for _ in range(30):
                    try:
                        os.kill(pid, 0)
                        time.sleep(0.05)
                    except ProcessLookupError:
                        break
            shutil.rmtree(data_dir / "control", ignore_errors=True)
            shutil.rmtree(data_dir / "www", ignore_errors=True)
            sys.exit(0)

        sys.exit(2)
        """
    )
    run_path.write_text(script, encoding="utf-8")
    run_path.chmod(0o755)
    return run_path


def _run_doctor_cli(repo: Path, *extra_args: str) -> tuple[int, dict]:
    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    proc = subprocess.run(
        [sys.executable, str(DOCTOR_SCRIPT), "--repo", str(repo), *extra_args, "--json"],
        env=env,
        text=True,
        capture_output=True,
        check=False,
    )
    payload = json.loads(proc.stdout)
    return proc.returncode, payload


class AgentVerifyPluginTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.contract = load_contract(REPO_ROOT)
        cls.plugin = next(p for p in cls.contract["plugins"] if p["name"] == "agent-verify")

    def test_antigravity_and_multi_host_package_contract(self):
        manifest = json.loads((PLUGIN_ROOT / ".antigravity-plugin" / "plugin.json").read_text(encoding="utf-8"))
        self.assertEqual("agent-verify", manifest["name"])
        self.assertEqual(self.plugin["version"], manifest["version"])
        self.assertTrue((PLUGIN_ROOT / manifest["logo"]).is_file())

        codex = json.loads((PLUGIN_ROOT / ".codex-plugin" / "plugin.json").read_text(encoding="utf-8"))
        self.assertEqual("./skills/", codex["skills"])
        self.assertEqual(self.plugin["version"], codex["version"])

        skill_text = (PLUGIN_ROOT / "skills" / "agent-verify" / "SKILL.md").read_text(encoding="utf-8")
        parts = skill_text.split("---", 2)
        self.assertEqual(3, len(parts))
        self.assertLessEqual(len(parts[2].encode("utf-8")), 24000)

        for relative in (
            "skills/agent-verify/SKILL.md",
            "pi/skills/agent-verify/SKILL.md",
            "openclaw/skills/agent-verify/SKILL.md",
        ):
            body = (PLUGIN_ROOT / relative).read_text(encoding="utf-8").lower()
            for host in ("claude code", "codex", "antigravity", "pi", "openclaw", "opencode", "hermes"):
                self.assertIn(host, body, f"{relative} omits {host}")

        # Self-contained skill directory (usable via standalone copy without full plugin root)
        skill_dir = PLUGIN_ROOT / "skills" / "agent-verify"
        for rel in (
            "references/adapter-contract.md",
            "references/evidence-and-proof.md",
            "references/journey-authoring.md",
            "scripts/verify-doctor.py",
        ):
            self.assertTrue((skill_dir / rel).is_file(), rel)
        self.assertTrue(os.access(DOCTOR_SCRIPT, os.X_OK))

    def test_prominent_pstack_attribution_across_docs(self):
        targets = (
            PLUGIN_ROOT / "README.md",
            PLUGIN_ROOT / "skills" / "agent-verify" / "SKILL.md",
            PLUGIN_ROOT / "NOTICE",
            REPO_ROOT / "README.md",
        )
        for path in targets:
            text = path.read_text(encoding="utf-8")
            with self.subTest(path=path.relative_to(REPO_ROOT).as_posix()):
                self.assertIn("Lauren Tan", text)
                self.assertIn("poteto", text)
                self.assertIn("https://github.com/cursor/plugins/tree/main/pstack", text)
        self.assertIn("MIT License", (PLUGIN_ROOT / "LICENSE").read_text(encoding="utf-8"))

    def test_core_methodology_rules_present_in_canonical_skill(self):
        body = (PLUGIN_ROOT / "skills" / "agent-verify" / "SKILL.md").read_text(encoding="utf-8").lower()
        for phrase in (
            ".verify/",
            ".hive/verify/",
            "zero dependency on hive",
            "read-back",
            "outside `--data-dir`",
            "baseline-vs-head",
            "fail closed",
            "never loosen gates",
            "[unrun]",
            "docs_or_adapter_drift",
            "product_regression",
        ):
            self.assertIn(phrase, body, phrase)

    def test_verify_doctor_static_and_live_standalone_cli_repo(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "app"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".verify"
            _write_docs(verify_dir)
            _write_cli_adapter(verify_dir)

            rc, static_report = _run_doctor_cli(repo)
            self.assertEqual(0, rc, static_report)
            self.assertTrue(static_report["ok"])
            self.assertEqual(".verify", static_report["verify_dir"])
            self.assertEqual("verify", static_report["schema_family"])
            self.assertEqual(["cli"], static_report["surfaces"])

            rc_live, live_report = _run_doctor_cli(repo, "--live")
            self.assertEqual(0, rc_live, live_report)
            self.assertTrue(live_report["ok"])
            names = {c["name"] for c in live_report["checks"]}
            for required in (
                "live_negative_doctor",
                "live_launch",
                "live_positive_doctor",
                "live_cleanup_idempotent",
                "live_evidence_survival",
                "live_post_cleanup_doctor",
                "live_checkout_immutable",
            ):
                self.assertIn(required, names)

    def test_verify_doctor_live_web_surface_with_real_http_server(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "webapp"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".verify"
            _write_docs(verify_dir)
            _write_web_adapter(verify_dir)

            rc, report = _run_doctor_cli(repo, "--live")
            self.assertEqual(0, rc, report)
            self.assertTrue(report["ok"])
            self.assertEqual(["web"], report["surfaces"])
            names = {c["name"] for c in report["checks"]}
            self.assertIn("live_port_listening", names)
            self.assertIn("live_port_closed", names)

    def test_verify_doctor_hive_verify_interop(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "hiveapp"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".hive" / "verify"
            _write_docs(verify_dir)
            _write_cli_adapter(verify_dir, schema_prefix="hive-verify")

            rc, report = _run_doctor_cli(repo, "--live")
            self.assertEqual(0, rc, report)
            self.assertTrue(report["ok"])
            self.assertEqual(".hive/verify", report["verify_dir"])
            self.assertEqual("hive", report["schema_family"])

            # .hive/verify/ strictly expects hive-verify-* schemas under auto policy
            _write_cli_adapter(verify_dir, schema_prefix="verify")
            rc_bad, report_bad = _run_doctor_cli(repo)
            self.assertEqual(1, rc_bad, report_bad)
            self.assertFalse(report_bad["ok"])
            info_check = next(c for c in report_bad["checks"] if c["name"] == "info_contract")
            self.assertFalse(info_check["ok"])

    def test_verify_doctor_fails_closed_on_missing_and_ambiguous_verify_dirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "empty"
            repo.mkdir()
            _init_git_repo(repo)

            rc_missing, missing = _run_doctor_cli(repo)
            self.assertEqual(1, rc_missing)
            self.assertFalse(missing["ok"])

            _write_docs(repo / ".verify")
            _write_cli_adapter(repo / ".verify", schema_prefix="verify")
            _write_docs(repo / ".hive" / "verify")
            _write_cli_adapter(repo / ".hive" / "verify", schema_prefix="hive-verify")

            rc_ambig, ambig = _run_doctor_cli(repo)
            self.assertEqual(1, rc_ambig)
            self.assertFalse(ambig["ok"])
            self.assertIn("--verify-dir", ambig["checks"][0]["message"])

            rc_explicit, explicit = _run_doctor_cli(repo, "--verify-dir", ".verify")
            self.assertEqual(0, rc_explicit, explicit)
            self.assertTrue(explicit["ok"])

    def test_verify_doctor_rejects_symlinks_world_writable_and_escaping_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "sec"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".verify"
            _write_docs(verify_dir)
            run_path = _write_cli_adapter(verify_dir)

            rc_esc, esc = _run_doctor_cli(repo, "--verify-dir", "../outside")
            self.assertEqual(1, rc_esc)
            self.assertFalse(esc["ok"])

            # Repo root '.' rejected as --verify-dir
            rc_dot, dot = _run_doctor_cli(repo, "--verify-dir", ".")
            self.assertEqual(1, rc_dot)
            self.assertFalse(dot["ok"])
            self.assertFalse(next(c["ok"] for c in dot["checks"] if c["name"] == "verify_dir_containment"))

            # Arbitrary symlink or FIFO inside .verify/ rejected
            stray_link = verify_dir / "escape.rb"
            stray_link.symlink_to("/etc/passwd")
            rc_stray, stray = _run_doctor_cli(repo)
            self.assertEqual(1, rc_stray)
            self.assertFalse(next(c["ok"] for c in stray["checks"] if c["name"] == "verify_dir_tree_hygiene"))
            stray_link.unlink()

            fifo_path = verify_dir / "pipe"
            os.mkfifo(fifo_path)
            rc_fifo, fifo = _run_doctor_cli(repo)
            self.assertEqual(1, rc_fifo)
            self.assertFalse(next(c["ok"] for c in fifo["checks"] if c["name"] == "verify_dir_tree_hygiene"))
            fifo_path.unlink()

            # World-writable adapter rejected
            run_path.chmod(0o777)
            rc_ww, ww = _run_doctor_cli(repo)
            self.assertEqual(1, rc_ww)
            self.assertIn("world-writable", next(c["message"] for c in ww["checks"] if c["name"] == "adapter_executable"))

            # Non-executable adapter rejected
            run_path.chmod(0o644)
            rc_nx, nx = _run_doctor_cli(repo)
            self.assertEqual(1, rc_nx)
            self.assertIn("not executable", next(c["message"] for c in nx["checks"] if c["name"] == "adapter_executable"))

            # Symlinked adapter rejected
            outside_script = Path(tmp) / "real-run"
            run_path.replace(outside_script)
            outside_script.chmod(0o755)
            run_path.symlink_to(outside_script)
            rc_sym, sym = _run_doctor_cli(repo)
            self.assertEqual(1, rc_sym)
            self.assertIn("symlink", next(c["message"] for c in sym["checks"] if c["name"] == "adapter_executable"))

    def test_verify_doctor_rejects_missing_docs_bad_links_and_stubs(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "docs"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".verify"
            _write_docs(verify_dir)
            _write_cli_adapter(verify_dir)

            # Remove journey file
            (verify_dir / "features" / "create-item.md").unlink()
            rc, report = _run_doctor_cli(repo)
            self.assertEqual(1, rc)
            self.assertFalse(next(c["ok"] for c in report["checks"] if c["name"] == "documentation_files"))

            # Restore journey with escaping link and stub marker
            (verify_dir / "features" / "create-item.md").write_text(
                "# Create\n\nSee [secret](../../README.md).\nREPLACE_ME\n",
                encoding="utf-8",
            )
            rc2, report2 = _run_doctor_cli(repo)
            self.assertEqual(1, rc2)
            self.assertFalse(next(c["ok"] for c in report2["checks"] if c["name"] == "documentation_links"))
            self.assertFalse(next(c["ok"] for c in report2["checks"] if c["name"] == "stub_detector"))

    def test_verify_doctor_rejects_info_checkout_mutation_and_schema_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "mut"
            repo.mkdir()
            _init_git_repo(repo)
            verify_dir = repo / ".verify"
            _write_docs(verify_dir)
            _write_cli_adapter(verify_dir, mutate_on_info=True, missing_cleanup_cap=True)

            rc, report = _run_doctor_cli(repo)
            self.assertEqual(1, rc)
            self.assertFalse(next(c["ok"] for c in report["checks"] if c["name"] == "info_checkout_immutable"))
            self.assertFalse(next(c["ok"] for c in report["checks"] if c["name"] == "info_contract"))

    def test_verify_doctor_live_catches_fake_doctor_wrong_sha_port_rules_and_evidence_deletion(self):
        cases = [
            ("fake_doctor", {"always_ok_doctor": True}, "live_negative_doctor"),
            ("wrong_sha", {"wrong_sha": "0" * 40}, "live_launch"),
            ("cli_forbids_port", {"extra_launch_fields": 'payload["port"] = 12345'}, "live_launch"),
            ("launch_drops_surface", {"info_surfaces": '["web", "cli"]'}, "live_launch"),
            ("writable_path_parent_overlap_abs", {"extra_launch_fields": 'payload["writable_paths"] = [str(data_dir)]'}, "live_launch"),
            ("writable_path_parent_overlap_dot", {"extra_launch_fields": 'payload["writable_paths"] = ["."]'}, "live_launch"),
            (
                "writable_path_symlink",
                {"extra_launch_fields": '(data_dir / "link").symlink_to(data_dir / "state"); payload["writable_paths"] = [str(data_dir / "link")]'},
                "live_launch",
            ),
            ("doctor_omits_instance_id", {"omit_doctor_instance_id": True}, "live_positive_doctor"),
            ("evidence_deleted", {"delete_sibling_evidence": True}, "live_evidence_survival"),
            ("non_idempotent_cleanup", {"non_idempotent_cleanup": True}, "live_cleanup_idempotent"),
        ]
        for label, kwargs, expected_failed_check in cases:
            with self.subTest(case=label), tempfile.TemporaryDirectory() as tmp:
                repo = Path(tmp) / label
                repo.mkdir()
                _init_git_repo(repo)
                verify_dir = repo / ".verify"
                _write_docs(verify_dir)
                _write_cli_adapter(verify_dir, **kwargs)

                rc, report = _run_doctor_cli(repo, "--live")
                self.assertEqual(1, rc, report)
                self.assertFalse(report["ok"])
                check = next(c for c in report["checks"] if c["name"] == expected_failed_check)
                self.assertFalse(check["ok"], report)

    def test_verify_doctor_live_web_catches_unbound_port_and_leaked_listener(self):
        with tempfile.TemporaryDirectory() as tmp:
            # 1. Stub web adapter that never binds 127.0.0.1:<port>
            repo_unbound = Path(tmp) / "unbound"
            repo_unbound.mkdir()
            _init_git_repo(repo_unbound)
            _write_docs(repo_unbound / ".verify")
            _write_web_adapter(repo_unbound / ".verify", skip_bind=True)

            rc_u, rep_u = _run_doctor_cli(repo_unbound, "--live")
            self.assertEqual(1, rc_u, rep_u)
            self.assertFalse(next(c["ok"] for c in rep_u["checks"] if c["name"] == "live_port_listening"))

            # 2. Web adapter whose cleanup deletes control/pid but leaks the listener
            repo_leak = Path(tmp) / "leak"
            repo_leak.mkdir()
            _init_git_repo(repo_leak)
            _write_docs(repo_leak / ".verify")
            pid_sink = Path(tmp) / "leaked.pid"
            _write_web_adapter(
                repo_leak / ".verify",
                leak_server_on_cleanup=True,
                external_pid_sink=pid_sink,
            )
            try:
                rc_l, rep_l = _run_doctor_cli(repo_leak, "--live")
                self.assertEqual(1, rc_l, rep_l)
                self.assertFalse(next(c["ok"] for c in rep_l["checks"] if c["name"] == "live_port_closed"))
            finally:
                if pid_sink.is_file():
                    try:
                        os.kill(int(pid_sink.read_text(encoding="utf-8").strip()), 15)
                    except OSError:
                        pass

    def test_verify_doctor_rejects_port_flag_on_cli_and_closes_adapter_stdin(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "cli-defensive"
            repo.mkdir()
            _init_git_repo(repo)
            _write_docs(repo / ".verify")
            _write_cli_adapter(repo / ".verify", read_stdin_on_info=True)

            # Reading stdin in adapter returns EOF immediately (DEVNULL), never hangs
            rc_ok, rep_ok = _run_doctor_cli(repo)
            self.assertEqual(0, rc_ok, rep_ok)

            # Passing --live --port on cli-only adapter fails closed
            rc_port, rep_port = _run_doctor_cli(repo, "--live", "--port", "45678")
            self.assertEqual(1, rc_port, rep_port)
            self.assertFalse(next(c["ok"] for c in rep_port["checks"] if c["name"] == "live_port_config"))


if __name__ == "__main__":
    unittest.main()
