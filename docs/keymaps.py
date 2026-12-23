#!/usr/bin/env python3
"""Show keymaps.toml as the cheatsheet, and check it.

    keymaps.py pick     search the bindings in fzf, print the chosen one
    keymaps.py text     print the whole cheatsheet as plain text
    keymaps.py check    validate it, then list nvim leader maps keymaps.toml lacks

`dothelp` runs pick and text; the pre-commit hook runs check.
"""

import re
import os
import subprocess
import sys
import tempfile
import tomllib

DOCS = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(DOCS)
SOURCE = os.path.join(REPO, "keymaps.toml")

ROW_KEYS = {"keys", "desc", "mode", "note", "tags", "enter"}


def fail(msg):
    print(f"keymaps.toml: {msg}", file=sys.stderr)
    sys.exit(1)


def load():
    try:
        with open(SOURCE, "rb") as f:
            data = tomllib.load(f)
    except FileNotFoundError:
        fail(f"not found at {SOURCE}")
    except tomllib.TOMLDecodeError as e:
        fail(f"not valid TOML: {e}")

    groups = data.get("group")
    if not isinstance(groups, list) or not groups:
        fail("needs at least one [[group]]")
    ids = set()
    for g in groups:
        if not isinstance(g.get("title"), str):
            fail("every [[group]] needs a title")
        for c in g.get("card", []):
            where = f'card "{c.get("id", "?")}" in group "{g["title"]}"'
            for field in ("id", "title"):
                if not isinstance(c.get(field), str):
                    fail(f"{where}: needs a {field}")
            if c["id"] in ids:
                fail(f'card id "{c["id"]}" is used twice')
            ids.add(c["id"])
            if not isinstance(c.get("rows"), list):
                fail(f"{where}: needs rows = [ ... ]")
            for i, r in enumerate(c["rows"], 1):
                if not isinstance(r, dict):
                    fail(f"{where}, row {i}: write it as {{ keys = ..., desc = ... }}")
                extra = set(r) - ROW_KEYS
                if extra:
                    fail(f"{where}, row {i}: unknown field {', '.join(sorted(extra))}")
                if not all(isinstance(r.get(k), str) for k in ("keys", "desc")):
                    fail(f"{where}, row {i}: needs keys and desc")
                if not all(isinstance(r.get(k, ""), str) for k in ("mode", "note", "tags", "enter")):
                    fail(f"{where}, row {i}: mode, note, tags and enter are strings")
    return groups


# Where the descriptions start. docs/cheatsheet.lua wraps long lines to this column too.
TEXT_COL = 26


def text():
    """The cheatsheet as plain text. docs/cheatsheet.lua colours it by
    shape: "# group", "## card", two spaces before keys, more before notes."""
    out = ["L is Space (the leader)   C- Ctrl   A- Alt   S- Shift   |  or"]
    for g in load():
        out += ["", "# " + g["title"]]
        for c in g.get("card", []):
            out += ["", "## " + c["title"]]
            if c.get("sub"):
                out.append(c["sub"])
            for r in c["rows"]:
                mode = "".join(f" [{m}]" for m in r.get("mode", "").split())
                # Keys too long for the column push the description right.
                out.append(f"  {r['keys']}".ljust(TEXT_COL - 2) + "  " + r["desc"] + mode)
                if r.get("note"):
                    out.append(" " * TEXT_COL + r["note"])
    print("\n".join(out))


# Catppuccin Mocha, with the roles of nvim/lua/config/tokens.lua.
COLORS = {
    "app": "180;190;254",    # lavender
    "topic": "137;180;250",  # blue
    "keys": "250;179;135",   # peach
    "mode": "203;166;247",   # mauve
    "muted": "127;132;156",  # overlay1
}

MODES = {
    "n": "normal", "v": "visual", "x": "visual", "o": "operator-pending",
    "i": "insert", "c": "command line", "ins": "insert", "cmd": "normal (vi command)",
}


def paint(role, s, bold=False):
    return f"\033[{'1;' if bold else ''}38;2;{COLORS[role]}m{s}\033[0m"


def spell_out(keys):
    """'L g h' -> 'Space g h', 'C-S-a' -> 'Ctrl+Shift+a'."""
    names = {"C": "Ctrl", "A": "Alt", "S": "Shift"}
    combos = []
    for combo in keys.split(" | "):
        caps = combo.split(" ")
        if caps[0] == "L" and len(caps) > 1:
            caps[0] = "Space"
        combos.append(" ".join(
            re.sub(r"^(?:[CAS]-)+(?=.)", lambda m: "".join(names[k] + "+" for k in m[0][::2]), cap)
            for cap in caps
        ))
    return " | ".join(combos)


def entries():
    """One dict per row, with the app and topic it belongs to. Cards outside
    the Neovim group name their app in the title: "Sway: windows", "tmux"."""
    for g in load():
        for c in g.get("card", []):
            if g["title"] == "Neovim":
                app, topic = "Neovim", c["title"]
            else:
                app, _, topic = c["title"].partition(": ")
            for r in c["rows"]:
                yield {**r, "app": app, "topic": topic, "sub": c.get("sub", ""),
                       "modes": r.get("mode", "n" if app == "Neovim" else "").split()}


def details(e):
    """Everything about one binding, coloured, for the terminal."""
    place = paint("app", e["app"], bold=True)
    if e["topic"]:
        place += paint("muted", " > ") + paint("topic", e["topic"], bold=True)
    fields = [("Keys", paint("keys", spell_out(e["keys"]), bold=True)), ("Action", e["desc"])]
    if e["modes"]:
        names = dict.fromkeys(MODES.get(m, m) for m in e["modes"])
        fields.append(("Mode", paint("mode", ", ".join(names))))
    if e.get("note"):
        fields.append(("Note", e["note"]))
    if e.get("tags"):
        fields.append(("Tags", paint("topic", e["tags"])))
    if e["sub"]:
        fields.append(("Section", e["sub"]))
    return "\n".join([place] + [f"  {paint('muted', k.ljust(8))} {v}" for k, v in fields])


def choose():
    """The entry picked in fzf, or None."""
    rows = list(entries())
    head = ("APP", "TOPIC", "KEYS", "MODE", "ACTION")
    cells = [(e["app"], e["topic"], re.sub(r"(^|\| )L (?=\S)", r"\1Space ", e["keys"]),
              " ".join(e["modes"]), e["desc"]) for e in rows]
    # One long key list must not widen the column for every row; it is cut here,
    # and the row's tail still has it in full.
    widths = [min(24, max(len(c[i]) for c in cells + [head])) for i in range(4)]

    def line(c, roles):
        fit = [s if len(s) <= w else s[:w - 1] + "…" for s, w in zip(c, widths)]
        out = [paint(role, s.ljust(w)) for role, s, w in zip(roles, fit, widths)]
        return "  ".join(out + [c[4]])

    lines = ["\t" + line(head, ["muted"] * 4)]
    for i, (e, c) in enumerate(zip(rows, cells)):
        # Tags, notes and spelled-out keys trail the row, so "ctrl" finds C- too.
        extra = [x for x in (e.get("tags"), e.get("note"), spell_out(e["keys"])) if x and x != c[2]]
        tail = "  " + paint("muted", " · ".join(extra)) if extra else ""
        lines.append(f"{i}\t" + line(c, ("app", "topic", "keys", "mode")) + tail)

    # fzf puts the best match first; "begin" lets the columns beat the notes on a tie.
    res = subprocess.run(
        ["fzf", "--ansi", "--delimiter=\t", "--with-nth=2", "--header-lines=1",
         "--layout=reverse", "--height=100%", "--no-multi", "--no-hscroll",
         "--tiebreak=begin,index", "--prompt=keys> "],
        input="\n".join(lines), stdout=subprocess.PIPE, text=True,
    )
    if res.returncode == 0:
        return rows[int(res.stdout.split("\t", 1)[0])]
    if res.returncode not in (1, 130):  # 1 no match, 130 Esc
        sys.exit(res.returncode)
    return None


def pick():
    e = choose()
    if e:
        print(details(e))


def normalize(lhs):
    """Letter case matters in a map ('yf' is not 'yF'); in <C-x> names it does not."""
    return re.sub(r"<[^>]+>", lambda m: m.group(0).lower(), lhs)


def combo_to_lhs(combo):
    """'L g h s' -> ' ghs'; 'L Space' -> '  '. None if it is not a leader combo."""
    caps = combo.split(" ")
    if caps[0] != "L":
        return None
    out = []
    for i, cap in enumerate(caps):
        if (i == 0 and cap == "L") or cap == "Space":
            out.append(" ")
        elif len(cap) == 1:
            out.append(cap)
        else:
            out.append(f"<{cap}>")
    return "".join(out)


# Lua run inside headless nvim: print every global leader map as "mode\tlhs".
# Buffer-local maps (gitsigns, codediff) only exist in their buffers, so they
# are out of reach here; the check covers what every buffer has.
NVIM_DUMP = r"""
local seen = {}
for _, m in ipairs({ "n", "x", "o", "i" }) do
  for _, k in ipairs(vim.api.nvim_get_keymap(m)) do
    if k.lhs:sub(1, 1) == " " and #k.lhs > 1 and not k.lhs:find("<Plug>", 1, true) then
      local line = m .. "\t" .. k.lhs
      if not seen[line] then
        seen[line] = true
        io.stdout:write(line .. "\n")
      end
    end
  end
end
"""


def nvim_leader_maps():
    try:
        # A state folder of its own: on exit the config saves the open files for the
        # start page, and this nvim would replace the user's list with an empty one.
        with tempfile.TemporaryDirectory() as state:
            res = subprocess.run(
                ["nvim", "--headless", "-c", "lua " + NVIM_DUMP.replace("\n", " "), "-c", "qa!"],
                capture_output=True, text=True, timeout=30, cwd=os.path.expanduser("~"),
                env={**os.environ, "XDG_STATE_HOME": state},
            )
    except FileNotFoundError:
        print("keymaps.py: nvim not found, skipping the nvim check", file=sys.stderr)
        return []
    except subprocess.TimeoutExpired:
        print("keymaps.py: nvim did not exit in 30s, skipping the nvim check", file=sys.stderr)
        return []
    maps = []
    for line in res.stdout.splitlines():
        mode, _, lhs = line.partition("\t")
        if lhs:
            maps.append((mode, lhs))
    return maps


def check():
    groups = load()
    documented = set()
    for g in groups:
        for c in g.get("card", []):
            for r in c["rows"]:
                for combo in r["keys"].split(" | "):
                    lhs = combo_to_lhs(combo)
                    if lhs:
                        documented.add(normalize(lhs))

    missing = sorted({lhs for _, lhs in nvim_leader_maps() if normalize(lhs) not in documented})
    if missing:
        print("nvim leader maps that keymaps.toml does not list:", file=sys.stderr)
        for lhs in missing:
            print("  <leader>" + lhs[1:].replace(" ", "<Space>"), file=sys.stderr)
        sys.exit(1)
    print("keymaps.toml is valid and lists every nvim leader map.")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "check":
        check()
    elif cmd == "pick":
        pick()
    elif cmd == "text":
        text()
    else:
        print("usage: keymaps.py pick|text|check", file=sys.stderr)
        sys.exit(2)
