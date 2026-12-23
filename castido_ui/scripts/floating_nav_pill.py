#!/usr/bin/env python3
import cairo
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


def parse_hex_rgb(hx, fallback=(0.043, 0.067, 0.125)):
    try:
        s = str(hx or '').strip().lstrip('#')
        if len(s) == 6:
            return (int(s[0:2], 16) / 255.0, int(s[2:4], 16) / 255.0, int(s[4:6], 16) / 255.0)
    except Exception:
        pass
    return fallback


def rounded_rect(cr, x, y, w, h, r):
    r = min(r, w / 2.0, h / 2.0)
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


class CastidoCairoPill(Gtk.Window):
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
        self.temp_hidden = False
        self.anchor = 'bottom-center'
        self.shape = 'pill'
        self.bg_hex = '#0B1120'
        self.accent_hex = '#00A3FF'
        self.win_w = 248
        self.win_h = 46
        self.cur_x = 0
        self.cur_y = 0
        self.cur_alpha = 0.22
        self.click_through = True
        self.is_shown = False
        self.hover_slot = None
        self.last_xid = None
        self.last_snap_cleanup = 0

        self.slots = [
            ('back', 32),
            ('home', 74),
            ('recent', 116),
            ('qr', 170),
            ('close', 218),
        ]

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

        self.area = Gtk.DrawingArea()
        self.area.set_size_request(self.win_w, self.win_h)
        self.area.add_events(
            Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.LEAVE_NOTIFY_MASK
        )
        self.area.connect('draw', self.on_draw)
        self.area.connect('motion-notify-event', self.on_motion)
        self.area.connect('leave-notify-event', self.on_leave)
        self.area.connect('button-press-event', self.on_press)
        self.add(self.area)

        self.set_default_size(self.win_w, self.win_h)
        self.realize()
        self._emit_xid()
        self.load_state(force=True)
        self._apply_click_through(True)
        self._show_at_pos()

        self.emit_raw('ready')

        GLib.timeout_add(320, self.load_state)
        GLib.timeout_add(70, self.update_proximity_and_visibility)
        GLib.timeout_add(1200, self.capture_active_snapshot)
        GLib.timeout_add(2000, self.check_parent_alive)

    def _apply_click_through(self, passthrough):
        if passthrough == self.click_through and self.get_window() is not None:
            return
        self.click_through = passthrough
        try:
            self.input_shape_combine_region(cairo.Region() if passthrough else None)
        except Exception:
            pass

    def _show_at_pos(self):
        if not self.enabled or self.suppress or self.temp_hidden:
            return
        self.reposition()
        if not self.is_shown:
            self.show_all()
            self.is_shown = True
        self.move(self.cur_x, self.cur_y)
        self._emit_xid()
        gw = self.get_window()
        if gw is not None:
            gw.raise_()

    def _emit_xid(self):
        try:
            gw = self.get_window()
            if gw is not None and isinstance(gw, GdkX11.X11Window):
                xid = gw.get_xid()
                if xid and xid != self.last_xid:
                    self.last_xid = xid
                    self.emit_raw(f'xid:{xid}')
        except Exception:
            pass

    def emit_raw(self, action):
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

    def _slot_at(self, px):
        for name, cx in self.slots:
            if abs(px - cx) <= 21:
                return name
        return None

    def on_motion(self, _w, ev):
        s = self._slot_at(ev.x)
        if s != self.hover_slot:
            self.hover_slot = s
            self.area.queue_draw()
        return False

    def on_leave(self, _w, _ev):
        if self.hover_slot is not None:
            self.hover_slot = None
            self.area.queue_draw()
        return False

    def on_press(self, _w, ev):
        if ev.button != 1:
            return True
        slot = self._slot_at(ev.x)
        if slot == 'close':
            self.temp_hidden = True
            self._apply_click_through(True)
            if self.is_shown:
                self.hide()
                self.is_shown = False
            return True
        if slot in ('home', 'recent', 'qr'):
            self.capture_active_snapshot()
        if slot in ('back', 'home', 'recent', 'qr'):
            self.emit_raw(slot)
        return True

    def on_draw(self, _w, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0, 0, 0, 0)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)

        a = max(0.0, min(1.0, self.cur_alpha))
        if a <= 0.01:
            return False

        pad_x, pad_y = 4, 4
        pw = self.win_w - pad_x * 2
        ph = self.win_h - pad_y * 2
        r = 12 if self.shape == 'rounded' else ph / 2.0

        br, bg, bb = parse_hex_rgb(self.bg_hex)
        ar, ag, ab = parse_hex_rgb(self.accent_hex, (0.0, 0.64, 1.0))

        # Soft outer shadow
        rounded_rect(cr, pad_x, pad_y + 1, pw, ph, r)
        cr.set_source_rgba(0, 0, 0, 0.36 * a)
        cr.fill()

        # Glass dark pill fill (native Cairo alpha — smooth on ALL compositors!)
        rounded_rect(cr, pad_x, pad_y, pw, ph, r)
        cr.set_source_rgba(br, bg, bb, 0.88 * a)
        cr.fill_preserve()

        # Accent border
        cr.set_source_rgba(ar, ag, ab, 0.58 * a)
        cr.set_line_width(1.25)
        cr.stroke()

        cy = self.win_h / 2.0

        # Vertical dividers
        cr.set_source_rgba(1, 1, 1, 0.14 * a)
        cr.set_line_width(1.0)
        for dx in (143, 195):
            cr.move_to(dx, cy - 9)
            cr.line_to(dx, cy + 9)
            cr.stroke()

        # Hover highlight
        if self.hover_slot is not None and a > 0.35:
            for name, cx in self.slots:
                if name == self.hover_slot:
                    cr.arc(cx, cy, 15, 0, 2 * math.pi)
                    if name == 'close':
                        cr.set_source_rgba(1.0, 0.32, 0.32, 0.24 * a)
                    else:
                        cr.set_source_rgba(1, 1, 1, 0.14 * a)
                    cr.fill()
                    break

        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)

        # 1) Back arrow (<-)
        bx = 32
        cr.set_source_rgba(1, 1, 1, 0.92 * a)
        cr.set_line_width(2.0)
        cr.move_to(bx + 6, cy)
        cr.line_to(bx - 6, cy)
        cr.move_to(bx - 1, cy - 5)
        cr.line_to(bx - 6, cy)
        cr.line_to(bx - 1, cy + 5)
        cr.stroke()

        # 2) Home icon (accent color)
        hx = 74
        cr.set_source_rgba(ar, ag, ab, 1.0 * a)
        cr.set_line_width(1.9)
        cr.move_to(hx - 7, cy - 0.5)
        cr.line_to(hx, cy - 7)
        cr.line_to(hx + 7, cy - 0.5)
        cr.stroke()
        cr.move_to(hx - 5, cy - 1)
        cr.line_to(hx - 5, cy + 6.5)
        cr.line_to(hx + 5, cy + 6.5)
        cr.line_to(hx + 5, cy - 1)
        cr.stroke()

        # 3) Recent Apps stacked layers
        lx = 116
        cr.set_source_rgba(1, 1, 1, 0.92 * a)
        cr.set_line_width(1.7)
        cr.move_to(lx, cy - 7)
        cr.line_to(lx + 7.5, cy - 2.5)
        cr.line_to(lx, cy + 2)
        cr.line_to(lx - 7.5, cy - 2.5)
        cr.close_path()
        cr.fill()
        cr.move_to(lx - 7.2, cy + 2.2)
        cr.line_to(lx, cy + 6.5)
        cr.line_to(lx + 7.2, cy + 2.2)
        cr.stroke()

        # 4) Green mini QR icon
        qx = 170
        gr, gg, gb = (0.22, 0.937, 0.49)
        cr.set_source_rgba(gr, gg, gb, 0.98 * a)
        cr.set_line_width(1.4)
        for ox, oy in ((-6.5, -6.5), (1.5, -6.5), (-6.5, 1.5)):
            rounded_rect(cr, qx + ox, cy + oy, 5, 5, 1.0)
            cr.stroke()
        cr.rectangle(qx + 1.8, cy + 1.8, 2.0, 2.0)
        cr.rectangle(qx + 4.8, cy + 4.8, 2.0, 2.0)
        cr.rectangle(qx + 4.8, cy + 1.8, 1.6, 1.6)
        cr.fill()

        # 5) Subtle X temp-hide button
        xx = 218
        if self.hover_slot == 'close':
            cr.set_source_rgba(1.0, 0.42, 0.42, 0.95 * a)
        else:
            cr.set_source_rgba(1, 1, 1, 0.55 * a)
        cr.set_line_width(1.8)
        cr.move_to(xx - 4.5, cy - 4.5)
        cr.line_to(xx + 4.5, cy + 4.5)
        cr.move_to(xx + 4.5, cy - 4.5)
        cr.line_to(xx - 4.5, cy + 4.5)
        cr.stroke()
        return False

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
            x, y = gx + 24, gy + sh - self.win_h - 14
        elif self.anchor == 'bottom-right':
            x, y = gx + sw - self.win_w - 24, gy + sh - self.win_h - 14
        elif self.anchor == 'top-center':
            x, y = gx + (sw - self.win_w) // 2, gy + 12
        else:
            x, y = gx + (sw - self.win_w) // 2, gy + sh - self.win_h - 14
        if (x, y) != (self.cur_x, self.cur_y):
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
                    self.accent_hex = str(d.get('accent', '#00A3FF'))
                    self.reposition()
                    self.area.queue_draw()
                    if (not self.enabled or self.suppress) and self.is_shown:
                        self.hide()
                        self.is_shown = False
            elif force:
                self.reposition()
        except Exception:
            pass
        return True

    def update_proximity_and_visibility(self):
        if not self.enabled or self.suppress:
            if self.is_shown:
                self.hide()
                self.is_shown = False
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

            if self.temp_hidden:
                if dist > 260:
                    self.temp_hidden = False
                return True

            if not self.is_shown:
                self._show_at_pos()

            # Smooth Cairo alpha: 0.22 faint visible anchor when far (100% click-through!) -> 1.0 near
            if dist <= 85:
                next_alpha = 1.0
            elif dist >= 240:
                next_alpha = 0.22
            else:
                next_alpha = 0.22 + 0.78 * (1.0 - (dist - 85.0) / 155.0)

            # Click-through whenever cursor is not near the pill (NEVER blocks app buttons underneath!)
            self._apply_click_through(dist > 165)

            if abs(next_alpha - self.cur_alpha) > 0.03:
                self.cur_alpha = next_alpha
                self.area.queue_draw()

            gw = self.get_window()
            if gw is not None:
                gw.raise_()
        except Exception:
            pass
        return True

    def _cleanup_closed_snaps(self):
        try:
            out = subprocess.check_output(
                ['wmctrl', '-l'],
                stderr=subprocess.DEVNULL,
                timeout=0.4,
            ).decode('utf-8', 'ignore')
            live_ids = set()
            for line in out.splitlines():
                parts = line.split()
                if parts and parts[0].startswith('0x'):
                    try:
                        live_ids.add(str(int(parts[0], 16)))
                    except Exception:
                        pass
            for fn in os.listdir(self.snap_dir):
                if fn.startswith('snap_') and fn.endswith('.png'):
                    wid = fn[5:-4]
                    if wid not in live_ids:
                        try:
                            os.remove(os.path.join(self.snap_dir, fn))
                        except Exception:
                            pass
        except Exception:
            pass

    def capture_active_snapshot(self):
        try:
            screen = Gdk.Screen.get_default()
            display = Gdk.Display.get_default()
            root = Gdk.get_default_root_window()
            if screen is None or display is None or root is None:
                return True
            active = screen.get_active_window()
            if active is None or not isinstance(active, GdkX11.X11Window):
                return True
            xid = active.get_xid()
            if xid <= 0 or (self.last_xid and xid == self.last_xid):
                return True
            try:
                pid_out = subprocess.check_output(
                    ['xdotool', 'getwindowpid', str(xid)],
                    stderr=subprocess.DEVNULL,
                    timeout=0.25,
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
                    timeout=0.25,
                ).decode('utf-8', 'ignore').lower()
                if any(d in wclass for d in DESKTOP_CLASS_TOKENS):
                    return True
            except Exception:
                wclass = ''
            try:
                title = subprocess.check_output(
                    ['xdotool', 'getwindowname', str(xid)],
                    stderr=subprocess.DEVNULL,
                    timeout=0.25,
                ).decode('utf-8', 'ignore').lower().strip()
                if title in ('desktop', 'castido 2.0 - universal os', 'castido 2.0'):
                    return True
                if any(b in title for b in BLOCKED_SNAP_TOKENS) or any(b in wclass for b in BLOCKED_SNAP_TOKENS):
                    return True
            except Exception:
                pass

            # Root-cropped composited capture: works cleanly for Nemo Files, Firefox, YouTube, Terminal!
            _, ox, oy = active.get_origin()
            rx = max(0, ox)
            ry = max(0, oy)
            rw = min(active.get_width(), root.get_width() - rx)
            rh = min(active.get_height(), root.get_height() - ry)
            if rw < 120 or rh < 90:
                return True
            pb = Gdk.pixbuf_get_from_window(root, rx, ry, rw, rh)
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
            self.last_snap_cleanup += 1
            if self.last_snap_cleanup >= 10:
                self.last_snap_cleanup = 0
                self._cleanup_closed_snaps()
        except Exception:
            pass
        return True


def main():
    if len(sys.argv) < 4:
        sys.exit(1)
    signal.signal(signal.SIGTERM, lambda *_: Gtk.main_quit())
    signal.signal(signal.SIGINT, lambda *_: Gtk.main_quit())
    win = CastidoCairoPill(sys.argv[1], sys.argv[2], sys.argv[3])
    win.connect('destroy', Gtk.main_quit)
    Gtk.main()


if __name__ == '__main__':
    main()
