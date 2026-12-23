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
from gi.repository import Gtk, Gdk, GLib


def parse_hex_rgb(hx, fallback=(0.04, 0.07, 0.13)):
    try:
        s = str(hx or '').strip().lstrip('#')
        if len(s) == 6:
            return (int(s[0:2], 16) / 255.0, int(s[2:4], 16) / 255.0, int(s[4:6], 16) / 255.0)
    except Exception:
        pass
    return fallback


class CastidoFloatingPill(Gtk.Window):
    def __init__(self, state_path, castido_pid):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.state_path = state_path
        self.castido_pid = int(castido_pid)
        self.last_mtime = 0.0
        self.enabled = True
        self.anchor = 'bottom-center'
        self.shape = 'pill'
        self.bg_hex = '#0B1120'
        self.accent_hex = '#00F5D4'
        self.win_w = 224
        self.win_h = 46
        self.cur_x = 0
        self.cur_y = 0
        self.active_visible = False
        self.css_provider = Gtk.CssProvider()

        self.set_decorated(False)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_accept_focus(False)
        self.set_focus_on_map(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.stick()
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

        GLib.timeout_add(400, self.load_state)
        GLib.timeout_add(240, self.check_active_window)
        GLib.timeout_add(70, self.update_proximity)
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
            background-color: rgba({int(r*255)}, {int(g*255)}, {int(b*255)}, 0.90);
            border: 1.5px solid rgba({int(ar*255)}, {int(ag*255)}, {int(ab*255)}, 0.72);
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
            min-width: 34px;
            min-height: 28px;
        }}
        .castido-btn:hover {{
            background: rgba(255, 255, 255, 0.14);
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
                    self.anchor = str(d.get('anchor', 'bottom-center'))
                    self.shape = str(d.get('shape', 'pill'))
                    self.bg_hex = str(d.get('color', '#0B1120'))
                    self.accent_hex = str(d.get('accent', '#00F5D4'))
                    self.apply_css()
                    self.reposition()
                    if not self.enabled and self.active_visible:
                        self.hide()
                        self.active_visible = False
            elif force:
                self.apply_css()
                self.reposition()
        except Exception:
            pass
        return True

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
        if not self.enabled:
            if self.active_visible:
                self.hide()
                self.active_visible = False
            return True
        apid = self.get_active_pid()
        # Show floating always-on-top pill ONLY when another app (e.g., YouTube fullscreen) covers Castido
        should_show = (apid is not None and apid != self.castido_pid and apid != os.getpid())
        if should_show and not self.active_visible:
            self.reposition()
            self.show_all()
            self.set_keep_above(True)
            self.active_visible = True
        elif not should_show and self.active_visible:
            self.hide()
            self.active_visible = False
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
            if dist <= 85:
                op = 1.0
            elif dist >= 280:
                op = 0.06
            else:
                op = 0.06 + 0.94 * (1.0 - (dist - 85.0) / 195.0)
            self.set_opacity(round(op, 2))
        except Exception:
            pass
        return True


def main():
    if len(sys.argv) < 3:
        sys.exit(1)
    signal.signal(signal.SIGTERM, lambda *_: Gtk.main_quit())
    signal.signal(signal.SIGINT, lambda *_: Gtk.main_quit())
    win = CastidoFloatingPill(sys.argv[1], sys.argv[2])
    win.connect('destroy', Gtk.main_quit)
    Gtk.main()


if __name__ == '__main__':
    main()
