#!/usr/bin/env python3
import json
import math
import os
import signal
import subprocess
import sys

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GdkX11', '3.0')
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import Gtk, Gdk, GdkX11, GdkPixbuf, GLib

BLOCKED_SNAP_TOKENS = ('polkit', 'synaptic', 'gparted', 'lxpolkit', 'password', 'pinentry')
DESKTOP_CLASS_TOKENS = ('nemo-desktop', 'xfdesktop', 'pcmanfm-desktop', 'castidonavpill')


def parse_hex_rgb(hx, fallback=(0.04, 0.07, 0.13)):
    try:
        s = str(hx or '').strip().lstrip('#')
        if len(s) == 6:
            return (int(s[0:2], 16) / 255.0, int(s[2:4], 16) / 255.0, int(s[4:6], 16) / 255.0)
    except Exception:
        pass
    return fallback


class CastidoFloatingPill(Gtk.Window):
    def __init__(self, state_path, castido_pid, snap_dir):
        # POPUP => X11 override_redirect=True (floats above YouTube F11 Fullscreen on Muffin/XFCE/Debian)
        super().__init__(type=Gtk.WindowType.POPUP)
        self.state_path = state_path
        self.castido_pid = int(castido_pid)
        self.snap_dir = snap_dir
        os.makedirs(self.snap_dir, exist_ok=True)

        self.last_mtime = 0.0
        self.enabled = True
        self.suppress = False
        self.anchor = 'bottom-center'
        self.shape = 'pill'
        self.bg_hex = '#0B1120'
        self.accent_hex = '#00F5D4'
        self.win_w = 236
        self.win_h = 46
        self.cur_x = 0
        self.cur_y = 0
        self.active_visible = False
        self.last_xid = None
        self.css_provider = Gtk.CssProvider()

        self.set_title('CastidoNavPill')
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_accept_focus(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_app_paintable(True)

        screen = self.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None and screen.is_composited():
            self.set_visual(visual)

        Gtk.StyleContext.add_provider_for_screen(
            screen,
            self.css_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self.pill = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
        self.pill.get_style_context().add_class('castido-pill')
        self.pill.set_border_width(4)

        def make_btn(label, tip, action, cls=''):
            b = Gtk.Button(label=label)
            b.set_tooltip_text(tip)
            b.set_can_focus(False)
            ctx = b.get_style_context()
            ctx.add_class('castido-btn')
            if cls:
                ctx.add_class(cls)
            b.connect('clicked', lambda _w: self.emit_action(action))
            return b

        self.pill.pack_start(make_btn('↩', 'Back', 'back'), True, True, 0)
        self.pill.pack_start(make_btn('⌂', 'Castido Home', 'home', 'accent'), True, True, 0)
        self.pill.pack_start(make_btn('⧉', 'Recent Apps', 'recent'), True, True, 0)
        self.pill.pack_start(make_btn('QR', 'Guest QR', 'qr', 'qr'), True, True, 0)

        self.add(self.pill)
        self.set_default_size(self.win_w, self.win_h)
        self.load_state(force=True)
        self.set_opacity(0.08)

        self.emit_action('ready')

        GLib.timeout_add(300, self.load_state)
        GLib.timeout_add(240, self.check_active_window)
        GLib.timeout_add(65, self.update_proximity)
        GLib.timeout_add(1100, self.capture_active_snapshot)
        GLib.timeout_add(2000, self.check_parent_alive)

    def emit_action(self, action):
        try:
            sys.stdout.write(action + '\n')
            sys.stdout.flush()
        except Exception:
            pass

    def check_parent_alive(self):
        try:
            os.kill(self.castido_pid, 0)
            return True
        except OSError:
            Gtk.main_quit()
            return False

    def apply_css(self):
        radius = 12 if self.shape == 'rounded' else 24
        r, g, b = parse_hex_rgb(self.bg_hex)
        ar, ag, ab = parse_hex_rgb(self.accent_hex, (0.0, 0.96, 0.83))
        css = f"""
        window {{ background: transparent; }}
        .castido-pill {{
            background-color: rgba({int(r*255)}, {int(g*255)}, {int(b*255)}, 0.92);
            border: 1.5px solid rgba({int(ar*255)}, {int(ag*255)}, {int(ab*255)}, 0.75);
            border-radius: {radius}px;
        }}
        .castido-btn {{
            background: transparent;
            border: none;
            border-radius: {max(8, radius - 4)}px;
            color: #f8fafc;
            font-weight: 800;
            font-size: 14px;
            padding: 4px 10px;
            min-width: 36px;
            min-height: 28px;
        }}
        .castido-btn:hover {{
            background: rgba(255, 255, 255, 0.18);
        }}
        .castido-btn.accent {{
            color: {self.accent_hex};
            font-size: 16px;
        }}
        .castido-btn.qr {{
            color: #38EF7D;
            font-size: 11px;
        }}
        """
        self.css_provider.load_from_data(css.encode('utf-8'))

    def reposition(self):
        display = Gdk.Display.get_default()
        if display is None:
            return
        mon = display.get_primary_monitor() or display.get_monitor(0)
        if mon is None:
            return
        geo = mon.get_geometry()
        sw, sh = geo.width, geo.height
        gx, gy = geo.x, geo.y
        if self.anchor == 'bottom-left':
            x, y = gx + 24, gy + sh - self.win_h - 16
        elif self.anchor == 'bottom-right':
            x, y = gx + sw - self.win_w - 24, gy + sh - self.win_h - 16
        elif self.anchor == 'top-center':
            x, y = gx + (sw - self.win_w) // 2, gy + 14
        else:
            x, y = gx + (sw - self.win_w) // 2, gy + sh - self.win_h - 16
        self.cur_x, self.cur_y = x, y
        self.move(x, y)

    def load_state(self, force=False):
        try:
            if os.path.exists(self.state_path):
                mt = os.path.getmtime(self.state_path)
                if force or mt != self.last_mtime:
                    self.last_mtime = mt
                    with open(self.state_path, 'r', encoding='utf-8') as f:
                        d = json.load(f)
                    self.enabled = bool(d.get('enabled', True))
                    self.suppress = bool(d.get('suppress', False))
                    self.anchor = str(d.get('anchor', 'bottom-center'))
                    self.shape = str(d.get('shape', 'pill'))
                    self.bg_hex = str(d.get('color', '#0B1120'))
                    self.accent_hex = str(d.get('accent', '#00F5D4'))
                    self.apply_css()
                    self.reposition()
                    if (not self.enabled or self.suppress) and self.active_visible:
                        self.hide()
                        self.active_visible = False
            elif force:
                self.apply_css()
                self.reposition()
        except Exception:
            pass
        return True

    def _emit_xid(self):
        try:
            gw = self.get_window()
            if gw is not None and isinstance(gw, GdkX11.X11Window):
                xid = gw.get_xid()
                if xid and xid != self.last_xid:
                    self.last_xid = xid
                    self.emit_action(f'xid:{xid}')
        except Exception:
            pass

    def get_active_pid(self):
        try:
            out = subprocess.check_output(
                ['xdotool', 'getactivewindow', 'getwindowpid'],
                stderr=subprocess.DEVNULL,
                timeout=0.35,
            ).decode('utf-8', 'ignore').strip()
            return int(out) if out else None
        except Exception:
            return None

    def check_active_window(self):
        if not self.enabled or self.suppress:
            if self.active_visible:
                self.hide()
                self.active_visible = False
            return True
        apid = self.get_active_pid()
        should_show = (apid is not None and apid != self.castido_pid and apid != os.getpid())
        if should_show and not self.active_visible:
            self.reposition()
            self.show_all()
            self.set_keep_above(True)
            self._emit_xid()
            self.active_visible = True
        elif not should_show and self.active_visible:
            self.hide()
            self.active_visible = False
        elif should_show and self.active_visible:
            gw = self.get_window()
            if gw is not None:
                gw.raise_()
        return True

    def update_proximity(self):
        if not self.active_visible:
            return True
        try:
            display = Gdk.Display.get_default()
            if display is None:
                return True
            seat = display.get_default_seat()
            ptr = seat.get_pointer() if seat else None
            if ptr is None:
                return True
            _scr, px, py = ptr.get_position()
            cx = self.cur_x + self.win_w / 2.0
            cy = self.cur_y + self.win_h / 2.0
            dist = math.hypot(px - cx, py - cy)
            if dist <= 90:
                op = 1.0
            elif dist >= 290:
                op = 0.08
            else:
                op = 0.08 + 0.92 * (1.0 - (dist - 90.0) / 200.0)
            self.set_opacity(round(op, 2))
        except Exception:
            pass
        return True

    def capture_active_snapshot(self):
        try:
            out = subprocess.check_output(
                ['xdotool', 'getactivewindow'],
                stderr=subprocess.DEVNULL,
                timeout=0.35,
            ).decode('utf-8', 'ignore').strip()
            if not out:
                return True
            xid = int(out)
            if xid <= 0:
                return True
            try:
                pid_out = subprocess.check_output(
                    ['xdotool', 'getwindowpid', str(xid)],
                    stderr=subprocess.DEVNULL,
                    timeout=0.3,
                ).decode('utf-8', 'ignore').strip()
                apid = int(pid_out) if pid_out else 0
                if apid in (self.castido_pid, os.getpid()):
                    return True
            except Exception:
                pass
            try:
                wclass = subprocess.check_output(
                    ['xprop', '-id', str(xid), 'WM_CLASS'],
                    stderr=subprocess.DEVNULL,
                    timeout=0.3,
                ).decode('utf-8', 'ignore').lower()
                if any(d in wclass for d in DESKTOP_CLASS_TOKENS):
                    return True
            except Exception:
                wclass = ''
            try:
                title = subprocess.check_output(
                    ['xdotool', 'getwindowname', str(xid)],
                    stderr=subprocess.DEVNULL,
                    timeout=0.3,
                ).decode('utf-8', 'ignore').lower().strip()
                if title in ('desktop', 'castido 2.0 - universal os', 'castido 2.0'):
                    return True
                if any(b in title for b in BLOCKED_SNAP_TOKENS) or any(b in wclass for b in BLOCKED_SNAP_TOKENS):
                    return True
            except Exception:
                pass

            display = Gdk.Display.get_default()
            if display is None:
                return True
            foreign = GdkX11.X11Window.foreign_new_for_display(display, xid)
            if foreign is None:
                return True
            w = foreign.get_width()
            h = foreign.get_height()
            if w < 120 or h < 90:
                return True
            pb = Gdk.pixbuf_get_from_window(foreign, 0, 0, w, h)
            if pb is None:
                return True
            scaled = pb.scale_simple(320, 190, GdkPixbuf.InterpType.BILINEAR)
            if scaled is None:
                return True
            target = os.path.join(self.snap_dir, f'snap_{xid}.png')
            tmp = target + '.tmp'
            scaled.savev(tmp, 'png', [], [])
            if os.path.exists(tmp) and os.path.getsize(tmp) > 2048:
                os.replace(tmp, target)
            elif os.path.exists(tmp):
                os.remove(tmp)
        except Exception:
            pass
        return True


def main():
    if len(sys.argv) < 4:
        sys.exit(1)
    signal.signal(signal.SIGTERM, lambda *_: Gtk.main_quit())
    signal.signal(signal.SIGINT, lambda *_: Gtk.main_quit())
    win = CastidoFloatingPill(sys.argv[1], sys.argv[2], sys.argv[3])
    win.connect('destroy', Gtk.main_quit)
    Gtk.main()


if __name__ == '__main__':
    main()
