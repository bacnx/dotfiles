#!/usr/bin/env python3
"""control.py audio|brightness|notifications — the panels behind waybar's
sound, screen brightness and notification modules: a click on the module
opens one just below the bar, top-right.

  audio          speaker volume and mute, the output device; microphone
                 volume and mute, the input device; a button to pavucontrol
  brightness     a brightness slider and presets, through brightness.sh
  notifications  mako's notifications, newest first, each removable; clear
                 all and do not disturb, through notifications.sh

Clicking the module again, pressing Esc or clicking any other window closes
it; opening the other panel replaces it. GTK 3 with gtk-layer-shell
(packages gtk-layer-shell and python-gobject); sound goes through pactl, so it
works with PipeWire (pipewire-pulse) and PulseAudio alike.
"""
import html
import json
import os
import re
import signal
import subprocess
import sys
import time

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk, GtkLayerShell  # noqa: E402

try:                                    # GLib >= 2.84 moved it
    gi.require_version("GLibUnix", "2.0")
    from gi.repository import GLibUnix  # noqa: E402
    signal_add = GLibUnix.signal_add
except (ValueError, ImportError):
    signal_add = GLib.unix_signal_add

HERE = os.path.dirname(os.path.realpath(__file__))
BRIGHTNESS = os.path.join(HERE, "brightness.sh")
NOTIFICATIONS = os.path.join(HERE, "notifications.sh")
RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
PIDFILE = os.path.join(RUN, "waybar-control.pid")   # "<pid> <mode>" of the open panel
CLOSED = os.path.join(RUN, "waybar-control.closed")  # "<time> <mode>" of the last focus-out close

CSS = b"""
@define-color base     #1e1e2e;
@define-color surface0 #313244;
@define-color surface1 #45475a;
@define-color overlay0 #6c7086;
@define-color text     #cdd6f4;
@define-color subtext0 #a6adc8;
@define-color crust    #11111b;
@define-color mauve    #cba6f7;
@define-color yellow   #f9e2af;
@define-color peach    #fab387;
@define-color pink     #f5c2e7;

* {
    font-family: "JetBrainsMono Nerd Font";
    font-size: 13px;
    text-shadow: none;
    -gtk-icon-shadow: none;
}
window { background: transparent; }
.panel {
    background: alpha(@base, 0.82);
    border: 1px solid alpha(@text, 0.08);
    border-radius: 14px;
    padding: 14px 16px;
    color: @text;
    min-width: 300px;
}
.title  { font-weight: bold; }
.audio .title      { color: @mauve; }
.brightness .title { color: @yellow; }
.value  { color: @subtext0; }
.section {
    color: @overlay0;
    font-size: 11px;
    font-weight: bold;
    margin-top: 6px;
}
.hint { color: @overlay0; font-size: 11px; }
separator { background: alpha(@text, 0.08); min-height: 1px; margin: 4px 0; }

button {
    background: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    color: @text;
    border-radius: 8px;
    padding: 4px 8px;
    min-height: 0;
    transition: background 0.15s ease;
}
button:hover { background: alpha(@text, 0.08); }
button:active { background: alpha(@text, 0.14); }
.icon {
    font-size: 17px;
    min-width: 26px;
    padding: 2px 4px;
}
.audio .icon      { color: @mauve; }
.brightness .icon { color: @yellow; }
.icon.muted       { color: @overlay0; }
.device           { padding: 5px 8px; }
.device label     { color: @subtext0; }
.device.active label { color: @text; }
.audio .device.active label:first-child { color: @mauve; }
.preset {
    background: alpha(@surface0, 0.7);
    padding: 4px 0;
}
.preset:hover { background: @surface1; }
.footer { margin-top: 2px; }

/* Notifications: one row each, icon, bold summary, dim body. */
.notifications { min-width: 380px; }
.notifications .title { color: @pink; }
.note { padding: 8px 4px 8px 6px; }
.summary { font-weight: bold; }
.urgent .summary { color: @peach; }
.low .summary { color: @subtext0; }
.body { color: @subtext0; }
.when { color: @overlay0; font-size: 11px; }
.glyph { color: @pink; font-size: 20px; }
.close { color: @overlay0; padding: 0 6px; }
.close:hover { color: @text; }
.empty { padding: 28px 0; }
.empty .glyph { color: @overlay0; font-size: 28px; }
.device.on label { color: @pink; }
/* Scrollbar: a thin pill, no track. The GTK theme (Breeze) adds a border
   line, padding, margins and an inset ring that turns blue on hover, so
   every box property is reset here, not just the colours. */
scrollbar, scrollbar trough {
    background: transparent;
    border: none;
    box-shadow: none;
    padding: 0;
    margin: 0;
}
scrollbar { margin-left: 4px; }
scrollbar trough { min-width: 4px; }
scrollbar slider {
    min-width: 4px;
    min-height: 30px;
    margin: 0;
    border: none;
    border-radius: 2px;
    box-shadow: none;
    background: alpha(@text, 0.2);
}
scrollbar slider:hover  { background: alpha(@text, 0.35); }
scrollbar slider:active { background: alpha(@text, 0.5); }

scale { padding: 6px 0; }
scale trough {
    min-height: 6px;
    border: none;
    border-radius: 3px;
    background: alpha(@surface0, 0.9);
}
scale highlight { border-radius: 3px; }
.audio scale highlight      { background: @mauve; }
.brightness scale highlight { background: @yellow; }
scale.muted highlight       { background: @overlay0; }
scale slider {
    min-width: 16px;
    min-height: 16px;
    margin: -5px;
    border: none;
    border-radius: 8px;
    background: @text;
    background-image: none;
    box-shadow: 0 1px 3px alpha(@crust, 0.5);
}
"""


# --- one panel at a time ---------------------------------------------------

def ours(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return b"control.py" in f.read()
    except OSError:
        return False


def claim(mode):
    """Take the panel slot. False means this click only closes the open one."""
    try:
        with open(PIDFILE) as f:
            pid, old = f.read().split()
        if ours(pid):
            os.kill(int(pid), signal.SIGTERM)
            if old == mode:
                return False
    except (OSError, ValueError):
        pass
    # A click on the module first takes focus from the open panel, which
    # closes itself; the click that follows must not reopen it.
    try:
        with open(CLOSED) as f:
            when, old = f.read().split()
        if old == mode and time.time() - float(when) < 0.5:
            return False
    except (OSError, ValueError):
        pass
    with open(PIDFILE, "w") as f:
        f.write(f"{os.getpid()} {mode}")
    return True


def release():
    try:
        with open(PIDFILE) as f:
            if f.read().split()[0] == str(os.getpid()):
                os.remove(PIDFILE)
    except (OSError, IndexError):
        pass


# --- helpers ---------------------------------------------------------------

class Latest:
    """Runs a command for the newest value only. Values that arrive while a
    run is busy replace each other and the last one runs next, so dragging a
    slider never queues up a backlog (DDC/CI takes ~100 ms a write)."""

    def __init__(self, argv_for, idle=None):
        self.argv_for, self.idle = argv_for, idle
        self.busy, self.pending, self.changed = False, None, 0.0

    def set(self, value):
        self.changed = time.monotonic()
        if self.busy:
            self.pending = value
        else:
            self._start(value)

    def recent(self):
        """True while our own change is still in flight or just landed: a
        refresh then must not move the slider under the pointer."""
        return self.busy or time.monotonic() - self.changed < 0.6

    def _start(self, value):
        self.busy = True
        proc = Gio.Subprocess.new(self.argv_for(value), Gio.SubprocessFlags.NONE)
        proc.wait_async(None, self._done)

    def _done(self, proc, result):
        proc.wait_finish(result)
        self.busy = False
        if self.pending is not None:
            value, self.pending = self.pending, None
            self._start(value)
        elif self.idle:
            self.idle()

    def flush(self):
        """At exit: run the value still waiting, so the last move sticks."""
        if self.pending is not None:
            subprocess.run(self.argv_for(self.pending))
            self.pending = None


def label(text="", cls=None, xalign=0.0, **kw):
    w = Gtk.Label(label=text, xalign=xalign, **kw)
    if cls:
        w.get_style_context().add_class(cls)
    return w


def button(text, cls, on_click):
    b = Gtk.Button(label=text)
    for c in cls.split():
        b.get_style_context().add_class(c)
    b.connect("clicked", lambda _b: on_click())
    return b


def slider(on_change):
    s = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
    s.set_draw_value(False)
    s.set_hexpand(True)
    s.get_adjustment().set_page_increment(5)
    s.handler = s.connect("value-changed", lambda w: on_change(int(w.get_value())))
    return s


def set_quietly(scale, value):
    scale.handler_block(scale.handler)
    scale.set_value(value)
    scale.handler_unblock(scale.handler)


def header(title):
    row = Gtk.Box(spacing=8)
    value = label(cls="value", xalign=1.0)
    row.pack_start(label(title, "title"), False, False, 0)
    row.pack_end(value, False, False, 0)
    return row, value


def run(*argv):
    return subprocess.run(argv, capture_output=True, text=True).stdout


def detach(*argv):
    subprocess.Popen(argv, start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# --- sound -----------------------------------------------------------------

def short_name(desc):
    """'Navi 21/23 HDMI/DP Audio Controller Digital Stereo (HDMI) [Mi Monitor]'
    -> 'Mi Monitor (HDMI)'; 'Built-in Audio Analog Stereo' -> 'Built-in Audio'."""
    m = re.search(r"\[(.+)\]\s*$", desc)
    if m:
        port = re.search(r"\((HDMI|DisplayPort|DP)[^)]*\)", desc)
        return m.group(1) + (f" ({port.group(1)})" if port else "")
    return re.sub(r" (Analog|Digital|Pro)( (Stereo|Surround [\d.]+))?$| Mono$", "", desc)


class Channel(Gtk.Box):
    """Volume, mute and device choice for the default sink or source."""

    def __init__(self, kind, title, icons):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.kind, self.icons = kind, icons   # icons: (muted, low, mid, high)
        self.target = f"@DEFAULT_{kind.upper()}@"
        self.devices_shown = None
        self.is_muted = False
        self.volume = Latest(lambda v: ["pactl", f"set-{kind}-volume", self.target, f"{v}%"])

        row, self.value = header(title)
        self.pack_start(row, False, False, 0)

        line = Gtk.Box(spacing=6)
        self.mute = button(icons[3], "icon", self.toggle_mute)
        self.mute.set_tooltip_text("Mute")
        self.scale = slider(self.on_slide)
        line.pack_start(self.mute, False, False, 0)
        line.pack_start(self.scale, True, True, 0)
        self.pack_start(line, False, False, 0)

        self.devices = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.pack_start(self.devices, False, False, 0)

    def icon_for(self, vol, muted):
        if muted:
            return self.icons[0]
        return self.icons[1 if vol < 34 else 2 if vol < 67 else 3]

    def on_slide(self, vol):
        self.volume.set(vol)
        self.value.set_text(f"{vol}%")
        self.mute.set_label(self.icon_for(vol, self.is_muted))

    def toggle_mute(self):
        detach("pactl", f"set-{self.kind}-mute", self.target, "toggle")

    def choose(self, name):
        detach("pactl", f"set-default-{self.kind}", name)

    def update(self, devices, default):
        dev = next((d for d in devices if d["name"] == default), None)
        self.set_sensitive(dev is not None)
        if dev is None:
            self.value.set_text("no device")
            self.is_muted = True
            return
        vol = max(int(ch["value_percent"].rstrip("%")) for ch in dev["volume"].values())
        self.is_muted = dev["mute"]
        if not self.volume.recent():
            set_quietly(self.scale, min(vol, 100))
            self.value.set_text("muted" if self.is_muted else f"{vol}%")
        self.mute.set_label(self.icon_for(vol, self.is_muted))
        self.mute.set_tooltip_text("Unmute" if self.is_muted else "Mute")
        for w, on in ((self.mute, self.is_muted), (self.scale, self.is_muted)):
            ctx = w.get_style_context()
            (ctx.add_class if on else ctx.remove_class)("muted")

        shown = [(d["name"], d["description"]) for d in devices], default
        if shown == self.devices_shown:
            return
        self.devices_shown = shown
        for child in self.devices.get_children():
            child.destroy()
        if len(devices) < 2:          # nothing to choose between
            return
        for d in devices:
            active = d["name"] == default
            b = Gtk.Button()
            box = Gtk.Box(spacing=8)
            box.pack_start(label("󰄬" if active else " "), False, False, 0)
            name = label(short_name(d["description"]), ellipsize=3, max_width_chars=32)
            box.pack_start(name, True, True, 0)
            b.add(box)
            b.set_tooltip_text(d["description"])
            ctx = b.get_style_context()
            ctx.add_class("device")
            if active:
                ctx.add_class("active")
            b.connect("clicked", lambda _b, n=d["name"]: self.choose(n))
            self.devices.pack_start(b, False, False, 0)
        self.devices.show_all()


class AudioPanel(Gtk.Box):
    def __init__(self, app):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.out = Channel("sink", "Volume", ("󰝟", "󰕿", "󰖀", "󰕾"))
        self.mic = Channel("source", "Microphone", ("󰍭", "󰍬", "󰍬", "󰍬"))
        self.pack_start(self.out, False, False, 0)
        self.pack_start(Gtk.Separator(), False, False, 0)
        self.pack_start(self.mic, False, False, 0)
        self.pack_start(Gtk.Separator(), False, False, 0)

        def mixer():
            detach("pavucontrol")
            app.close()
        foot = Gtk.Box(spacing=6)
        foot.get_style_context().add_class("footer")
        foot.pack_start(button("󰓃  Sound settings", "device", mixer), True, True, 0)
        self.pack_start(foot, False, False, 0)

        self.refresh()
        self.watch()

    def refresh(self):
        try:
            info = json.loads(run("pactl", "-f", "json", "info"))
            sinks = json.loads(run("pactl", "-f", "json", "list", "sinks"))
            sources = json.loads(run("pactl", "-f", "json", "list", "sources"))
        except json.JSONDecodeError:
            return False
        sources = [s for s in sources if not s["name"].endswith(".monitor")]
        self.out.update(sinks, info.get("default_sink_name"))
        self.mic.update(sources, info.get("default_source_name"))
        self.pending = None
        return False

    def watch(self):
        """Refresh on sink, source and default-device changes from anywhere
        (keys, pavucontrol, a headset plugged in)."""
        self.pending = None
        self.sub = Gio.Subprocess.new(["pactl", "subscribe"], Gio.SubprocessFlags.STDOUT_PIPE)
        stream = Gio.DataInputStream.new(self.sub.get_stdout_pipe())
        event = re.compile(r" on (sink|source|server) ")

        def on_line(s, result):
            try:
                line, _ = s.read_line_finish_utf8(result)
            except GLib.Error:
                return
            if line is None:
                return
            if event.search(line) and self.pending is None:
                self.pending = GLib.timeout_add(40, self.refresh)
            s.read_line_async(GLib.PRIORITY_DEFAULT, None, on_line)
        stream.read_line_async(GLib.PRIORITY_DEFAULT, None, on_line)

    def stop(self):
        self.sub.force_exit()
        self.out.volume.flush()
        self.mic.volume.flush()


# --- brightness ------------------------------------------------------------

def waybar_brightness():
    detach("pkill", "-RTMIN+9", "-x", "waybar")


class BrightnessPanel(Gtk.Box):
    PRESETS = (10, 25, 50, 75, 100)
    ICONS = ("󰃞", "󰃟", "󰃠")

    def __init__(self, app):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        # The panel refreshes waybar once a drag settles, not on every write.
        os.environ["BRIGHTNESS_REFRESH"] = "0"
        self.level = Latest(lambda v: [BRIGHTNESS, "set", str(v)], idle=waybar_brightness)
        self.touched = False

        row, self.value = header("Brightness")
        self.value.set_text("…")
        self.pack_start(row, False, False, 0)

        line = Gtk.Box(spacing=6)
        self.icon = label(self.ICONS[2], "icon", xalign=0.5)
        self.scale = slider(self.on_slide)
        line.pack_start(self.icon, False, False, 0)
        line.pack_start(self.scale, True, True, 0)
        self.pack_start(line, False, False, 0)

        presets = Gtk.Box(spacing=6, homogeneous=True)
        for p in self.PRESETS:
            presets.pack_start(button(f"{p}%", "preset", lambda p=p: self.scale.set_value(p)),
                               True, True, 0)
        self.pack_start(presets, False, False, 0)

        self.where = label("", "hint")
        self.pack_start(self.where, False, False, 2)

        self.set_sensitive(False)     # until the current level is read
        self.read()

    def read(self):
        """brightness.sh get can take a moment over DDC/CI: read it without
        holding the panel back."""
        proc = Gio.Subprocess.new([BRIGHTNESS, "get"], Gio.SubprocessFlags.STDOUT_PIPE)

        def done(p, result):
            _ok, out, _err = p.communicate_utf8_finish(result)
            try:
                data = json.loads(out or "{}")
            except json.JSONDecodeError:
                data = {}
            if "percentage" not in data:
                self.value.set_text("")
                self.where.set_text("No screen whose brightness can be set")
                return
            pct = int(data["percentage"])
            set_quietly(self.scale, pct)
            self.show_level(pct)
            self.where.set_text(data.get("tooltip", "").split(":")[0])
            self.set_sensitive(True)
        proc.communicate_utf8_async(None, None, done)

    def show_level(self, pct):
        self.value.set_text(f"{pct}%")
        self.icon.set_text(self.ICONS[0 if pct < 34 else 1 if pct < 67 else 2])

    def on_slide(self, pct):
        self.touched = True
        self.level.set(pct)
        self.show_level(pct)

    def stop(self):
        self.level.flush()
        if self.touched:
            waybar_brightness()


# --- notifications ---------------------------------------------------------

def ago(t):
    if not t:
        return ""
    s = int(time.time() - t)
    if s < 60:
        return "now"
    if s < 3600:
        return f"{s // 60}m"
    if s < 86400:
        return f"{s // 3600}h"
    return time.strftime("%d %b", time.localtime(t))


def plain(text):
    """Bodies may carry markup (<b>, <a href>, &amp;): show just the text."""
    return html.unescape(re.sub(r"<[^>]+>", "", text or "")).strip()


def note_icon(n, size=32):
    """The notification's own image or icon, else its app's, else a bell."""
    icon = n.get("app_icon") or ""
    if icon.startswith("file://"):
        icon = icon[7:]
    if icon.startswith("/"):
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(icon, size, size, True)
            return Gtk.Image.new_from_pixbuf(pb)
        except GLib.Error:
            icon = ""
    gicon = None
    theme = Gtk.IconTheme.get_default()
    if icon and theme.has_icon(icon):
        gicon = Gio.ThemedIcon.new(icon)
    elif n.get("desktop_entry"):
        try:
            info = Gio.DesktopAppInfo.new(n["desktop_entry"] + ".desktop")
        except TypeError:
            info = None
        gicon = info.get_icon() if info else None
    if gicon is None and theme.has_icon((n.get("app_name") or "").lower()):
        gicon = Gio.ThemedIcon.new(n["app_name"].lower())
    if gicon is not None:
        img = Gtk.Image.new_from_gicon(gicon, Gtk.IconSize.DND)
        img.set_pixel_size(size)
        return img
    w = label("󰂚", "glyph", xalign=0.5)
    w.set_size_request(size, size)
    return w


class NotificationsPanel(Gtk.Box):
    def __init__(self, app):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.shown, self.newest, self.whens = None, 0, []

        row, self.count = header("Notifications")
        self.pack_start(row, False, False, 0)

        scroll = self.scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        scroll.add(self.list)
        self.pack_start(scroll, True, True, 0)
        self.pack_start(Gtk.Separator(), False, False, 0)

        foot = Gtk.Box(spacing=6, homogeneous=True)
        foot.get_style_context().add_class("footer")
        self.dnd = button("󰂛  Do not disturb", "device", self.toggle_dnd)
        self.clear_all = button("󰎟  Clear all", "device", self.clear)
        foot.pack_start(self.dnd, True, True, 0)
        foot.pack_start(self.clear_all, True, True, 0)
        self.pack_start(foot, False, False, 0)

        self.refresh()
        GLib.timeout_add_seconds(2, self.refresh)

    def refresh(self):
        try:
            notes = json.loads(run(NOTIFICATIONS, "list") or "[]")
        except json.JSONDecodeError:
            notes = []
        dnd = "do-not-disturb" in run("makoctl", "mode").split()
        ctx = self.dnd.get_style_context()
        (ctx.add_class if dnd else ctx.remove_class)("on")
        self.dnd.set_tooltip_text("On: only urgent notifications show" if dnd
                                  else "Off: every notification shows")
        self.count.set_text(str(len(notes)) if notes else "")
        self.clear_all.set_sensitive(bool(notes))

        newest = max((n["id"] for n in notes), default=0)
        if newest > self.newest:      # all of it counts as read now
            self.newest = newest
            detach(NOTIFICATIONS, "seen")
        key = [(n["id"], n["active"]) for n in notes]
        if key != self.shown:
            self.shown = key
            self.build(notes)
        for w, t in self.whens:
            w.set_text(ago(t))
        return True

    def build(self, notes):
        for child in self.list.get_children():
            child.destroy()
        self.whens = []
        if not notes:
            empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            empty.get_style_context().add_class("empty")
            empty.pack_start(label("󰂜", "glyph", xalign=0.5), False, False, 0)
            empty.pack_start(label("No notifications", "hint", xalign=0.5), False, False, 0)
            self.list.pack_start(empty, False, False, 0)
        for i, n in enumerate(notes):
            if i:
                self.list.pack_start(Gtk.Separator(), False, False, 0)
            self.list.pack_start(self.note(n), False, False, 0)
        self.list.show_all()
        GLib.idle_add(self.fit)

    MAX_HEIGHT = 460

    def fit(self):
        """Grow the list to its content, up to MAX_HEIGHT, then scroll. The
        scrolled window can't size itself to wrapped text (its natural
        height is taken at the wrong width), so measure at the real one."""
        width = self.scroll.get_allocated_width()
        if width <= 1:
            return True               # not laid out yet: try again
        _min, natural = self.list.get_preferred_height_for_width(width)
        self.scroll.set_min_content_height(min(natural, self.MAX_HEIGHT))
        return False

    def note(self, n):
        box = Gtk.Box(spacing=10)
        ctx = box.get_style_context()
        ctx.add_class("note")
        if n.get("urgency") in ("critical", "high"):
            ctx.add_class("urgent")
        elif n.get("urgency") == "low":
            ctx.add_class("low")

        icon = note_icon(n)
        icon.set_valign(Gtk.Align.START)
        box.pack_start(icon, False, False, 0)

        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        top = Gtk.Box(spacing=8)
        summary = plain(n.get("summary")) or n.get("app_name") or "Notification"
        top.pack_start(label(summary, "summary", ellipsize=3, max_width_chars=24), True, True, 0)
        when = label(ago(n.get("time")), "when", xalign=1.0)
        self.whens.append((when, n.get("time")))
        top.pack_end(when, False, False, 0)
        text.pack_start(top, False, False, 0)
        body = plain(n.get("body"))
        if body:
            b = label(body, "body", wrap=True, lines=3, ellipsize=3, max_width_chars=32)
            text.pack_start(b, False, False, 0)
        app = n.get("app_name") or ""
        if app and app != summary:
            text.pack_start(label(app, "hint"), False, False, 0)
        box.pack_start(text, True, True, 0)

        close = button("󰅖", "close", lambda: self.remove(n))
        close.set_valign(Gtk.Align.START)
        close.set_tooltip_text("Remove")
        box.pack_end(close, False, False, 0)
        return box

    def remove(self, n):
        if n["active"]:              # still on screen: take it off too
            run("makoctl", "dismiss", "-n", str(n["id"]))
        run(NOTIFICATIONS, "hide", str(n["id"]))
        self.refresh()

    def clear(self):
        run("makoctl", "dismiss", "--all")
        run(NOTIFICATIONS, "clear")
        self.refresh()

    def toggle_dnd(self):
        run(NOTIFICATIONS, "dnd")
        self.refresh()

    def stop(self):
        pass


# --- the window ------------------------------------------------------------

class App:
    def __init__(self, mode):
        self.mode = mode
        self.focused = False
        win = self.win = Gtk.Window(title=f"waybar-control-{mode}")
        win.set_visual(win.get_screen().get_rgba_visual())
        win.set_app_paintable(True)

        GtkLayerShell.init_for_window(win)
        GtkLayerShell.set_namespace(win, "waybar-control")
        GtkLayerShell.set_layer(win, GtkLayerShell.Layer.TOP)
        for edge, margin in ((GtkLayerShell.Edge.TOP, 6), (GtkLayerShell.Edge.RIGHT, 6)):
            GtkLayerShell.set_anchor(win, edge, True)
            GtkLayerShell.set_margin(win, edge, margin)
        # swayfx (0.6.1-2) takes an on-demand surface's keyboard focus back
        # as soon as it maps, which closed the panel at once. Exclusive keeps
        # it; a click on a window still sends focus-out (sway hands the focus
        # straight back), so a click elsewhere closes the panel as before.
        keyboard = (GtkLayerShell.KeyboardMode.EXCLUSIVE
                    if os.environ.get("SWAYSOCK")
                    and not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
                    else GtkLayerShell.KeyboardMode.ON_DEMAND)
        GtkLayerShell.set_keyboard_mode(win, keyboard)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_USER)

        panels = {"audio": AudioPanel, "brightness": BrightnessPanel,
                  "notifications": NotificationsPanel}
        self.panel = panels[mode](self)
        ctx = self.panel.get_style_context()
        ctx.add_class("panel")
        ctx.add_class(mode)
        win.add(self.panel)

        win.connect("key-press-event", self.on_key)
        win.connect("focus-in-event", self.on_focus_in)
        win.connect("focus-out-event", self.on_focus_out)
        win.connect("destroy", lambda _w: self.close())
        for sig in (signal.SIGTERM, signal.SIGINT):
            signal_add(GLib.PRIORITY_DEFAULT, sig, self.close)
        win.show_all()

    def on_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            self.close()

    def on_focus_in(self, *_):
        self.focused = True

    def on_focus_out(self, *_):
        if not self.focused:
            return
        with open(CLOSED, "w") as f:
            f.write(f"{time.time()} {self.mode}")
        self.close()

    def close(self, *_):
        if getattr(self, "closing", False):
            return False
        self.closing = True
        self.win.hide()
        Gtk.main_quit()
        return False


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in ("audio", "brightness", "notifications"):
        sys.exit(f"usage: {os.path.basename(sys.argv[0])} audio|brightness|notifications")
    if not claim(mode):
        return
    try:
        app = App(mode)
        Gtk.main()
        app.panel.stop()
    finally:
        release()


if __name__ == "__main__":
    main()
