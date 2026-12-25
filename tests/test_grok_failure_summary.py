"""Offline tests for scripts/grok-failure-summary.sh (AB#959).

Uses a fake gh and a fake Grok Build CLI (grok). Never calls GitHub or a model.
"""

from __future__ import annotations

import os
import stat
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "grok-failure-summary.sh"

GUID = "12345678-1234-1234-1234-123456789abc"
TOKEN = "ghp_abcdefghijklmnopqrstuvwxyz0123"
SECRET = "SuperSecretValue"
EMAIL = "someone@example.com"

FAKE_GH = """#!/usr/bin/env bash
if [[ "${FAKE_GH_FAIL:-}" == "1" ]]; then echo "HTTP 404" >&2; exit 1; fi
if [[ " $* " == *" --log-failed "* ]]; then
  printf 'job\\tstep\\tError: build failed\\n'
  printf 'job\\tstep\\tsubscription GUID_PLACEHOLDER\\n'
  printf 'job\\tstep\\ttoken TOKEN_PLACEHOLDER\\n'
  printf 'job\\tstep\\tclient secret=SECRET_PLACEHOLDER\\n'
  printf 'job\\tstep\\tcontact EMAIL_PLACEHOLDER\\n'
  exit 0
fi
printf 'workflow: PR checks\\nconclusion: %s\\nbranch: main\\nevent: pull_request\\n' "${FAKE_CONCLUSION:-failure}"
""".replace("GUID_PLACEHOLDER", GUID).replace("TOKEN_PLACEHOLDER", TOKEN).replace("SECRET_PLACEHOLDER", SECRET).replace("EMAIL_PLACEHOLDER", EMAIL)

FAKE_GROK = """#!/usr/bin/env bash
printf '%s\\n' "$@" > "$FAKE_CLI_ARGS"
for v in "GUID_PLACEHOLDER" "TOKEN_PLACEHOLDER" "SECRET_PLACEHOLDER" "EMAIL_PLACEHOLDER"; do
  if [[ " $* " == *"$v"* ]]; then echo LEAK > "$FAKE_CLI_ARGS.leak"; fi
done
[[ "${FAKE_CLI_FAIL:-}" == "1" ]] && { echo "cli error" >&2; exit 1; }
echo "### What failed"
echo "The build step failed."
""".replace("GUID_PLACEHOLDER", GUID).replace("TOKEN_PLACEHOLDER", TOKEN).replace("SECRET_PLACEHOLDER", SECRET).replace("EMAIL_PLACEHOLDER", EMAIL)


def _write_exe(path: Path, body: str) -> None:
    path.write_text(body)
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


@pytest.fixture()
def env(tmp_path: Path):
    bindir = tmp_path / "bin"
    bindir.mkdir()
    _write_exe(bindir / "fake-gh", FAKE_GH)
    _write_exe(bindir / "fake-grok", FAKE_GROK)
    e = dict(os.environ)
    e.update(
        {
            "GH_BIN": str(bindir / "fake-gh"),
            "GROK_CLI": str(bindir / "fake-grok"),
            "FAKE_CLI_ARGS": str(tmp_path / "cli-args"),
            "GITHUB_STEP_SUMMARY": str(tmp_path / "summary.md"),
        }
    )
    for key in ("XAI_API_KEY", "GROK_OFFLINE", "GROK_MODEL", "GROK_SANDBOX", "GROK_AUTH_CACHED"):
        e.pop(key, None)
    e["_tmp"] = str(tmp_path)
    return e


def run(env, *args: str, **extra: str) -> subprocess.CompletedProcess:
    e = dict(env)
    e.update(extra)
    return subprocess.run(["bash", str(SCRIPT), *args], env=e, capture_output=True, text=True, check=False)


def summary(env) -> str:
    p = Path(env["GITHUB_STEP_SUMMARY"])
    return p.read_text() if p.exists() else ""


def cli_args(env) -> list:
    p = Path(env["FAKE_CLI_ARGS"])
    return p.read_text().splitlines() if p.exists() else []


def test_script_is_executable() -> None:
    assert os.access(SCRIPT, os.X_OK)


@pytest.mark.parametrize("args", [(), ("abc",), ("--log-file",), ("123", "--log-file", "x")])
def test_usage_errors_exit_2(env, args) -> None:
    res = run(env, *args)
    assert res.returncode == 2
    assert "Usage:" in res.stderr


def test_missing_log_file_exits_1(env) -> None:
    res = run(env, "--log-file", str(Path(env["_tmp"]) / "missing.log"))
    assert res.returncode == 1
    assert "Could not read log file" in res.stderr


def test_successful_run_is_skipped(env) -> None:
    res = run(env, "124", FAKE_CONCLUSION="success")
    assert res.returncode == 0
    assert "not a failure" in res.stdout
    assert cli_args(env) == []


def test_gh_failure_exits_1(env) -> None:
    res = run(env, "123", FAKE_GH_FAIL="1")
    assert res.returncode == 1
    assert "Could not read run" in res.stderr


def test_offline_fallback_when_api_key_missing(env) -> None:
    res = run(env, "123")
    assert res.returncode == 0
    text = summary(env) + res.stdout
    assert "offline fallback" in text
    assert "XAI_API_KEY is not set" in text
    assert "Error: build failed" in text
    assert cli_args(env) == []


def test_offline_fallback_when_cli_missing(env) -> None:
    res = run(env, "123", XAI_API_KEY="test-key-not-real", GROK_CLI=str(Path(env["_tmp"]) / "nope"))
    assert res.returncode == 0
    assert "is not installed" in summary(env) + res.stdout


def test_grok_offline_flag_skips_model(env) -> None:
    res = run(env, "123", XAI_API_KEY="test-key-not-real", GROK_OFFLINE="true")
    assert res.returncode == 0
    assert "GROK_OFFLINE=true" in summary(env) + res.stdout
    assert cli_args(env) == []


def test_offline_summary_is_deterministic_and_redacted(env) -> None:
    log = Path(env["_tmp"]) / "failed.log"
    log.write_text(
        f"Error: deploy failed\nsubscription {GUID}\nfailed token {TOKEN}\n"
        f"failure secret={SECRET}\nerror mail {EMAIL}\n"
    )
    first = run(env, "--log-file", str(log), "--name", "deploy")
    Path(env["GITHUB_STEP_SUMMARY"]).unlink(missing_ok=True)
    second = run(env, "--log-file", str(log), "--name", "deploy")
    assert first.returncode == 0 and second.returncode == 0
    assert first.stdout == second.stdout
    for leaked in (GUID, TOKEN, SECRET, EMAIL):
        assert leaked not in first.stdout
    assert "<redacted" in first.stdout


def test_model_summary_uses_grok_headless_read_only(env) -> None:
    res = run(env, "123", XAI_API_KEY="test-key-not-real")
    assert res.returncode == 0, res.stderr
    args = cli_args(env)
    assert "-p" in args
    assert args[args.index("--model") + 1] == "grok-4.7"
    assert args[args.index("--sandbox") + 1] == "read-only"
    assert args[args.index("--output-format") + 1] == "plain"
    text = summary(env) + res.stdout
    assert "The build step failed." in text
    assert "Grok Build failure summary (AB#959)" in text
    assert not Path(env["FAKE_CLI_ARGS"] + ".leak").exists()
    assert "test-key-not-real" not in text
    assert "test-key-not-real" not in "\n".join(args)


def test_custom_model_is_passed(env) -> None:
    res = run(env, "123", XAI_API_KEY="test-key-not-real", GROK_MODEL="grok-test-model")
    assert res.returncode == 0
    args = cli_args(env)
    assert args[args.index("--model") + 1] == "grok-test-model"


def test_cli_failure_falls_back_offline(env) -> None:
    res = run(env, "123", XAI_API_KEY="test-key-not-real", FAKE_CLI_FAIL="1")
    assert res.returncode == 0
    text = summary(env) + res.stdout
    assert "Grok Build CLI call failed" in text
    assert "Error: build failed" in text


def test_cached_login_allows_model_without_key(env) -> None:
    res = run(env, "123", GROK_AUTH_CACHED="true")
    assert res.returncode == 0
    assert "The build step failed." in summary(env) + res.stdout
