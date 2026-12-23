#!/usr/bin/env python3
"""The tmux popup behind `prefix + ?`: pick a binding, then do it in the pane.

    run.py popup           runs inside the popup
    run.py press CLIENT    runs after it closed, to press a tmux key

A binding runs only if it fits the pane: Neovim rows in nvim, zsh and Stow rows
at a zsh prompt, tmux rows anywhere. For the rest the popup shows the entry and
why it did not run.
"""

import glob
import os
import re
import subprocess
import sys
import termios
import tty

sys.dont_write_bytecode = True
import keymaps

# Cap names in keymaps.toml -> nvim's <> names.
NVIM_NAMES = {"Enter": "CR", "Space": "Space", "Tab": "Tab", "Esc": "Esc", "Up": "Up",
              "Down": "Down", "Left": "Left", "Right": "Right", "PageUp": "PageUp",
              "PageDown": "PageDown", "<": "lt"}


class NotRun(Exception):
    """Why the binding cannot run in this pane."""


def output(*cmd):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=2)
    except subprocess.TimeoutExpired:
        return None
    return res.stdout.rstrip("\n") if res.returncode == 0 else None


def tmux(*args):
    return output("tmux", *args) or ""


def nvim(sock, *args):
    # Without --headless the client starts a UI in the popup, and its escape codes
    # end up in the answer.
    return output("nvim", "--clean", "--headless", "--server", sock, *args)


def choose_combo(e):
    """The row's keys; asks which when it lists alternatives."""
    combos = e["keys"].split(" | ")
    # "C-s Left | Down": the prefix counts for every alternative.
    if e["app"] == "tmux" and combos[0].startswith("C-s "):
        combos = [c if c.startswith("C-s ") else "C-s " + c for c in combos]
    if len(combos) == 1:
        return combos[0]
    res = subprocess.run(
        ["fzf", "--layout=reverse", "--height=100%", "--prompt=which key> ", "--header=" + e["desc"]],
        input="\n".join(combos), stdout=subprocess.PIPE, text=True,
    )
    if res.returncode:
        sys.exit(0)
    return res.stdout.rstrip("\n")


def nvim_keys(combo):
    """'L f f' -> '<Space>ff'. None for rows that are not keys, like "word $"."""
    out = []
    for i, cap in enumerate(combo.split(" ")):
        if i == 0 and cap == "L" and " " in combo:
            cap = "Space"
        mods, key = re.fullmatch(r"((?:[CAS]-)*)(.+)", cap).groups()
        if key not in NVIM_NAMES and (len(key) > 1 or not key.isascii()):
            return None
        name = NVIM_NAMES.get(key)
        out.append(f"<{mods}{name or key}>" if mods or name else key)
    return "".join(out)


def nvim_socket(pane_pid):
    """The server socket of the nvim in the pane: the UI is one process and the
    server its child, so look through everything below the pane's shell."""
    children = {}
    for line in (output("ps", "-eo", "pid=,ppid=") or "").splitlines():
        pid, ppid = line.split()
        children.setdefault(ppid, []).append(pid)
    todo = [pane_pid]
    while todo:
        pid = todo.pop()
        run_dir = os.environ.get("XDG_RUNTIME_DIR", "")
        for sock in glob.glob(f"{run_dir}/nvim.{pid}.*") + glob.glob(f"/tmp/nvim.*/*/nvim.{pid}.*"):
            return sock
        todo += children.get(pid, [])
    raise NotRun("could not reach the nvim in this pane")


def run_nvim(e, pane):
    sock = nvim_socket(pane["pid"])
    mode = nvim(sock, "--remote-expr", "mode()")
    if not mode:
        raise NotRun("nvim is busy or waiting for a key")
    mode = {"V": "v", "\x16": "v"}.get(mode[0], mode[0])
    modes = [{"x": "v"}.get(m, m) for m in e["modes"]]

    before = ""
    if mode not in modes:
        if "n" not in modes:
            raise NotRun("it needs nvim in another mode")
        before, mode = "<C-\\><C-n>", "n"

    if e["keys"].startswith(":"):
        keys = (e.get("enter") or e["keys"] + "\r").replace("<", "<lt>").replace("\r", "<CR>")
    else:
        keys = nvim_keys(choose_combo(e))
        if not keys:
            raise NotRun("it is not a single key to press")
        # Many rows only exist in one place (a picker, a diff, the start page).
        # Elsewhere the same key is something else: `c` would start a change.
        if "built-in" not in e.get("note", ""):
            found = nvim(sock, "--remote-expr",
                         "maparg('%s', '%s')" % (keys.replace("'", "''"), mode))
            if not found:
                raise NotRun("that key is not mapped in this buffer")
    nvim(sock, "--remote-send", before + keys)


def run_shell(e, pane):
    if pane["in_mode"] != "0":
        tmux("send-keys", "-t", pane["id"], "-X", "cancel")
    if e["modes"]:
        # The pane does not tell which vi mode the line is in.
        if e["modes"] != ["ins", "cmd"]:
            raise NotRun("it depends on the vi mode of the command line")
        tmux("send-keys", "-t", pane["id"], choose_combo(e).replace("A-", "M-"))
        return
    if e.get("enter") == "":
        raise NotRun("it is only a pattern to follow")
    text = e.get("enter") or choose_combo(e) + "\r"
    # Text already typed would become part of the command, and in vi normal mode
    # (the prompt turns to ❮) letters are commands.
    row = pane["cursor_y"]
    line = tmux("capture-pane", "-p", "-t", pane["id"], "-S", row, "-E", row)
    if not line.rstrip().endswith("❯"):
        raise NotRun("the command line is not empty")
    tmux("send-keys", "-t", pane["id"], "-l", text)


def run_tmux(e, pane):
    combo = choose_combo(e)
    if not re.match(r"[CA]-", combo):
        raise NotRun("it only works in copy mode")
    # The popup still takes every key, so tmux.conf runs `press` once it is gone.
    tmux("set", "-g", "@dothelp_press", combo.replace("A-", "M-"))


def popup():
    e = keymaps.choose()
    if not e:
        return
    names = ("id", "pid", "in_mode", "cursor_y", "command")
    values = tmux("display-message", "-p",
                  "#{pane_id}\t#{pane_pid}\t#{pane_in_mode}\t#{cursor_y}\t#{pane_current_command}")
    pane = dict(zip(names, values.split("\t")))
    try:
        if e["app"] == "tmux":
            run_tmux(e, pane)
        elif e["app"] == "Neovim" and pane["command"] == "nvim":
            run_nvim(e, pane)
        elif e["app"] in ("zsh", "Stow") and pane["command"] == "zsh":
            run_shell(e, pane)
        else:
            raise NotRun(f"it is for {e['app']}, and this pane runs {pane['command']}")
    except NotRun as why:
        print(keymaps.details(e))
        print("\n" + keymaps.paint("muted", f"Not run: {why}. Press any key to close."), flush=True)
        fd = sys.stdin.fileno()
        old = termios.tcgetattr(fd)
        try:
            tty.setcbreak(fd)
            os.read(fd, 1)
        finally:
            termios.tcsetattr(fd, termios.TCSADRAIN, old)


def press(client):
    keys = tmux("show", "-gqv", "@dothelp_press")
    if keys:
        tmux("set", "-gu", "@dothelp_press")
        # -K gives them to the client, so they go through tmux's own bindings.
        tmux("send-keys", "-K", "-c", client, *keys.split(" "))


if __name__ == "__main__":
    if sys.argv[1:] == ["popup"]:
        popup()
    elif len(sys.argv) == 3 and sys.argv[1] == "press":
        press(sys.argv[2])
    else:
        print("usage: run.py popup|press CLIENT", file=sys.stderr)
        sys.exit(2)
