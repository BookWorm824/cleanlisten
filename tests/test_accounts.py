"""Each person signing in to their own Claude or ChatGPT inside CleanListen (cleanlisten_accounts.py,
as CleanView's). The owner, 2026-12-02: "my sister has 2 accounts, and once she signs in, it won't
let her change". A fake `claude` stands in for Claude Code: it reports the PC's own account
normally, and another person's when pointed at a CleanListen sign-in folder (CLAUDE_CONFIG_DIR)
someone has signed in to. Nothing here signs anyone in or out for real."""
import base64
import importlib.machinery
import importlib.util
import json
import os
import queue
import subprocess
import sys
import tkinter as tk
import types
from pathlib import Path

import pytest

import cleanlisten_accounts as accounts
import cleanlisten_claude as cc
import cleanlisten_gpt as gpt
from conftest import REPO

FAKE = r'''
import json, os, sys
folder = os.environ.get("CLAUDE_CONFIG_DIR")
if folder:
    signed = os.path.exists(os.path.join(folder, "signed.txt"))
    who = open(os.path.join(folder, "signed.txt")).read() if signed else None
else:
    who = os.environ.get("FAKE_PC_ACCOUNT") or None
print(json.dumps({"loggedIn": bool(who), "authMethod": "claude.ai" if who else "none",
                  "email": who}))
'''


@pytest.fixture(autouse=True)
def fresh(monkeypatch):
    import shutil
    shutil.rmtree(accounts.ACCOUNTS, ignore_errors=True)
    for k in ("CLAUDE_CONFIG_DIR", "CODEX_HOME"):
        monkeypatch.delenv(k, raising=False)
    yield
    shutil.rmtree(accounts.ACCOUNTS, ignore_errors=True)
    cc.use("claude")


# ---------------------------------------------------------------------------------------------
# the folders
# ---------------------------------------------------------------------------------------------
def test_kept_with_cleanlisten_in_the_tests_own_folder():
    assert str(accounts.ACCOUNTS).startswith(os.environ["LOCALAPPDATA"])
    assert accounts.APP_DATA == cc.APP_DATA == gpt.APP_DATA        # CleanRead and ReadAloud share it


def test_pc_sign_in_used_until_someone_signs_in_here():
    assert accounts.home("claude") is None
    assert "CLAUDE_CONFIG_DIR" not in accounts.env("claude", {})
    assert "CLAUDE_CONFIG_DIR" not in cc._env() and "CODEX_HOME" not in gpt._env()


def test_new_sign_in_only_used_once_kept():
    d = accounts.new_folder("claude")
    assert accounts.home("claude") is None, "nothing changes while signing in"
    accounts.keep("claude", d)
    assert accounts.home("claude") == d
    assert accounts.env("claude", {})["CLAUDE_CONFIG_DIR"] == str(d)
    assert accounts.env("chatgpt", {}) == {}, "each AI separately"


def test_switching_again_removes_the_old_one():
    first = accounts.new_folder("chatgpt")
    accounts.keep("chatgpt", first)
    second = accounts.new_folder("chatgpt")
    assert first.exists(), "the old one stays until the new one worked"
    accounts.keep("chatgpt", second)
    assert not first.exists()
    assert gpt._env()["CODEX_HOME"] == str(second)


def test_given_up_sign_in_cleared_next_time():
    abandoned = accounts.new_folder("claude")
    accounts.new_folder("claude")
    assert not abandoned.exists()


def test_sign_out_goes_back_to_the_pc():
    d = accounts.new_folder("claude")
    accounts.keep("claude", d)
    accounts.forget("claude")
    assert accounts.home("claude") is None and not d.exists()


def test_a_paid_key_is_never_used_whoever_is_signed_in(monkeypatch):
    monkeypatch.setenv("ANTHROPIC_API_KEY", "x")
    monkeypatch.setenv("OPENAI_API_KEY", "x")
    for ai in ("claude", "chatgpt"):
        accounts.keep(ai, accounts.new_folder(ai))
    assert "ANTHROPIC_API_KEY" not in cc._env() and "OPENAI_API_KEY" not in gpt._env()


def test_gemini_isnt_offered_another_account():
    assert not cc.can_switch("gemini") and cc.who("gemini") == ""
    with pytest.raises(cc.ClaudeError):
        cc.start_other_account("gemini")


# ---------------------------------------------------------------------------------------------
# Claude, with a fake Claude Code
# ---------------------------------------------------------------------------------------------
@pytest.fixture
def fake_claude(tmp_path, monkeypatch):
    (tmp_path / "fake_claude.py").write_text(FAKE, encoding="utf8")
    if os.name == "nt":
        exe = tmp_path / "claude.cmd"
        exe.write_text(f'@"{sys.executable}" -I "{tmp_path / "fake_claude.py"}" %*\n')
    else:
        exe = tmp_path / "claude"
        exe.write_text(f'#!/bin/sh\nexec "{sys.executable}" -I "{tmp_path / "fake_claude.py"}" "$@"\n')
        exe.chmod(0o755)
    monkeypatch.setattr(cc, "find_claude", lambda: str(exe))
    monkeypatch.setenv("FAKE_PC_ACCOUNT", "owner@example.com")
    opened = []
    real = cc.open_sign_in
    monkeypatch.setattr(cc, "open_sign_in", lambda provider=None, folder=None: opened.append((provider, folder)))
    return types.SimpleNamespace(opened=opened, real=real, exe=exe)


def test_whose_account(fake_claude):
    assert cc.status("claude") == "ok"
    assert cc.who("claude") == "owner@example.com" and not cc.own_account("claude")


def test_someone_else_signs_in_and_out(fake_claude):
    folder = cc.start_other_account("claude")
    assert fake_claude.opened == [("claude", folder)], "the sign-in opens in CleanListen's own folder"
    assert not cc.other_account_ready(folder, "claude")
    (folder / "signed.txt").write_text("sister@example.com")
    assert cc.other_account_ready(folder, "claude")
    assert cc.who("claude") == "owner@example.com", "not used until kept"
    cc.keep_account(folder, "claude")
    assert cc.who("claude") == "sister@example.com" and cc.own_account("claude")
    assert cc.status("claude") == "ok"
    assert cc._env()["CLAUDE_CONFIG_DIR"] == str(folder), "questions use hers"
    # and her other account, after that
    second = cc.start_other_account("claude")
    (second / "signed.txt").write_text("sister.work@example.com")
    assert cc.who("claude") == "sister@example.com"
    cc.keep_account(second, "claude")
    assert cc.who("claude") == "sister.work@example.com" and not folder.exists()
    cc.sign_out("claude")
    assert cc.who("claude") == "owner@example.com" and "CLAUDE_CONFIG_DIR" not in cc._env()


def test_no_one_signed_in_on_the_pc(fake_claude, monkeypatch):
    monkeypatch.delenv("FAKE_PC_ACCOUNT")
    assert cc.status("claude") == "signed_out" and cc.who("claude") == ""


def test_questions_go_to_the_account_in_use(fake_claude, monkeypatch):
    seen = []
    monkeypatch.setattr(cc.subprocess, "run", lambda args, **kw: seen.append(kw["env"]) or types.SimpleNamespace(
        returncode=1, stdout=b"", stderr=b"not logged in"))
    folder = accounts.new_folder("claude")
    accounts.keep("claude", folder)
    with pytest.raises(cc.ClaudeError):
        cc.run("hello", "be brief")
    assert seen and seen[-1]["CLAUDE_CONFIG_DIR"] == str(folder)


@pytest.mark.skipif(os.name != "nt", reason="the sign-in window is for Windows")
def test_another_account_signs_in_in_its_own_window(fake_claude, monkeypatch):
    opened = []
    monkeypatch.setattr(accounts.subprocess, "Popen", lambda args, **kw: opened.append((args, kw.get("env"))))
    monkeypatch.setattr(cc.subprocess, "Popen", lambda args, **kw: opened.append((args, kw.get("env"))))
    monkeypatch.setattr(cc, "find_claude", lambda: r"C:\Users\Some Tester\.local\bin\claude.exe")
    folder = accounts.new_folder("claude")
    fake_claude.real("claude", folder)
    args, env = opened[-1]
    assert args[:3] == ["cmd", "/c", "start"] and not any('\\"' in a for a in args)
    bat = Path(args[-1])
    assert r'"C:\Users\Some Tester\.local\bin\claude.exe" "auth" "login"' in bat.read_text(encoding="utf8")
    assert env["CLAUDE_CONFIG_DIR"] == str(folder) and "ANTHROPIC_API_KEY" not in env
    # the PC's own sign-in is the one it always was
    fake_claude.real("claude")
    args, env = opened[-1]
    assert "CLAUDE_CONFIG_DIR" not in env


@pytest.mark.skipif(os.name != "nt", reason="the sign-in window is for Windows")
def test_the_sign_in_program_really_runs(tmp_path):
    folder = tmp_path / "a folder with spaces"
    folder.mkdir()
    script = folder / "pretend sign-in.py"
    script.write_text("import sys; print('SIGNED-IN', sys.argv[1:])", encoding="utf8")
    bat = accounts.sign_in_script("claude", "Sign in to Claude", ["Sign in to Claude.", ""],
                                  [sys.executable, "-I", str(script), "auth", "login"])
    r = subprocess.run(["cmd", "/c", str(bat)], capture_output=True, text=True, encoding="utf8",
                       errors="replace", timeout=60)
    assert "Sign in to Claude." in r.stdout and "SIGNED-IN ['auth', 'login']" in r.stdout
    assert "not recognized" not in r.stdout + r.stderr


# ---------------------------------------------------------------------------------------------
# ChatGPT
# ---------------------------------------------------------------------------------------------
def token(email):
    claims = base64.urlsafe_b64encode(json.dumps({"email": email}).encode()).decode().rstrip("=")
    return json.dumps({"tokens": {"id_token": "x." + claims + ".y"}})


def test_chatgpt_email_read_from_its_sign_in(monkeypatch, tmp_path):
    pc = tmp_path / "pc_codex"
    pc.mkdir()
    (pc / "auth.json").write_text(token("owner@example.com"))
    monkeypatch.setenv("CODEX_HOME", str(pc))
    assert gpt.account_name() == "owner@example.com"
    folder = accounts.new_folder("chatgpt")
    assert gpt.account_name(folder) == ""
    (folder / "auth.json").write_text(token("kid@example.com"))
    assert gpt.account_name(folder) == "kid@example.com" and gpt.account_name() == "owner@example.com"
    accounts.keep("chatgpt", folder)
    assert gpt.account_name() == "kid@example.com" and cc.who("chatgpt") == "kid@example.com"
    assert gpt._env()["CODEX_HOME"] == str(folder)


def test_chatgpt_someone_else_signs_in(monkeypatch):
    opened = []
    monkeypatch.setattr(gpt, "find", lambda: "codex.exe")
    monkeypatch.setattr(gpt, "open_sign_in", lambda folder=None: opened.append(folder))
    monkeypatch.setattr(gpt, "signed_in", lambda folder=None: bool(folder) and (Path(folder) / "auth.json").exists())
    folder = cc.start_other_account("chatgpt")
    assert opened == [folder] and not cc.other_account_ready(folder, "chatgpt")
    (folder / "auth.json").write_text(token("kid@example.com"))
    assert cc.other_account_ready(folder, "chatgpt")
    cc.keep_account(folder, "chatgpt")
    assert cc.own_account("chatgpt") and not cc.own_account("claude")


# ---------------------------------------------------------------------------------------------
# the buttons (see-through windows: conftest.py)
# ---------------------------------------------------------------------------------------------
def load(name, file):
    loader = importlib.machinery.SourceFileLoader(name, str(REPO / file))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(mod)
    return mod


@pytest.fixture
def root():
    r = tk.Tk()
    yield r
    r.destroy()


def shown(w):
    return bool(w.winfo_manager())


def test_cleanlisten_says_whose_account_and_offers_another(root, fake_claude, monkeypatch):
    ui = load("cl_accounts_ui", "CleanListen.pyw")
    app = types.SimpleNamespace(q=queue.Queue())
    for k in ("_cc", "_provider", "_account_buttons", "_claude_status_thread"):
        setattr(app, k, getattr(ui.App, k).__get__(app))
    app.claude_lbl = tk.Label(root)
    app.claude_btn, app.switch_btn, app.signout_btn = (tk.Button(root) for _ in range(3))
    show = lambda *a: ui.App._show_claude_status(app, *a)      # noqa: E731
    cc.use("claude")
    app._claude_status_thread()
    msg = app.q.get()
    assert msg == ("claude_status", "ok", "claude", "owner@example.com")
    show(*msg[1:])
    assert "signed in as owner@example.com" in app.claude_lbl.cget("text")
    assert shown(app.switch_btn) and not shown(app.signout_btn) and not shown(app.claude_btn)
    # signed in to hers inside CleanListen: she can sign out of it again
    folder = accounts.new_folder("claude")
    (folder / "signed.txt").write_text("sister@example.com")
    accounts.keep("claude", folder)
    app._claude_status_thread()
    show(*app.q.get()[1:])
    assert "sister@example.com" in app.claude_lbl.cget("text") and shown(app.signout_btn)
    # nothing set up yet, or Gemini: no account buttons
    for st, prov in (("missing", "claude"), ("ok", "gemini")):
        cc.use(prov)
        show(st, prov)
        assert not shown(app.switch_btn) and not shown(app.signout_btn)
    # signing out asks first; "No" changes nothing
    cc.use("claude")
    monkeypatch.setattr(ui.messagebox, "askyesno", lambda *a, **k: False)
    ui.App.sign_out_account(app)
    assert accounts.home("claude") == folder


def test_readaloud_says_whose_account_and_offers_another(root, fake_claude):
    ui = load("ra_accounts_ui", "ReadAloud.pyw")
    app = types.SimpleNamespace(q=queue.Queue(), ai_busy=False, _px=lambda n: n)
    app._account_buttons = ui.App._account_buttons.__get__(app)
    app.ai_status, app.ai_btn = tk.Label(root), tk.Button(root)
    app.switch_btn, app.signout_btn = tk.Button(root), tk.Button(root)
    app._ai = lambda: "claude"
    ui.App._ai_status_thread(app, "claude")
    msg = app.q.get()
    assert msg == ("ai_status", "claude", "ok", "owner@example.com")
    ui.App._handle(app, msg)
    assert "signed in as owner@example.com" in app.ai_status.cget("text")
    assert shown(app.switch_btn) and not shown(app.signout_btn)
    app.ai_busy = True                      # while another account signs in
    ui.App._handle(app, msg)
    assert not shown(app.switch_btn)
