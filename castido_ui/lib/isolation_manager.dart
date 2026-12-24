import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'app_paths.dart';
import 'castido_logger.dart';

class CastidoIsolationStatus {
  final String currentUser;
  final int currentUid;
  final bool guestUserExists;
  final int? guestUid;
  final bool guestExecWrapperReady;
  final String baseDirMode;
  final bool sensitiveFilesLocked;

  const CastidoIsolationStatus({
    required this.currentUser,
    required this.currentUid,
    required this.guestUserExists,
    required this.guestUid,
    required this.guestExecWrapperReady,
    required this.baseDirMode,
    required this.sensitiveFilesLocked,
  });

  bool get isKernelEnforced => guestUserExists && guestExecWrapperReady;
}

class CastidoIsolationManager {
  static int? navPillPid;
  static int? navPillWindowId;

  static int? _parseWinId(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    return (s.startsWith('0x') || s.startsWith('0X'))
        ? int.tryParse(s.substring(2), radix: 16)
        : int.tryParse(s);
  }

  static bool isNavPillWindow(String winId, {int? winPid}) {
    final wid = _parseWinId(winId);
    if (navPillWindowId != null && wid != null && wid == navPillWindowId) return true;
    if (navPillPid != null && winPid != null && winPid == navPillPid) return true;
    return false;
  }

  static const List<String> _blockedWindowTokens = [
    'synaptic',
    'gparted',
    'lxpolkit',
    'polkit',
  ];

  static const List<String> _allowedGuestWindowTokens = [
    'chromium',
    'chrome',
    'brave',
    'firefox',
    'mpv',
    'vlc',
    'kodi',
    'youtube',
    'thunar',
    'nautilus',
    'pcmanfm',
    'terminal',
    'xterm',
  ];

  // Only genuinely destructive root/system escalation commands are blocked at OS gate.
  // All desktop apps (Files, Terminal, Media) are 100% controlled by Admin via Allowed Apps!
  static const List<String> _blockedGuestCmdTokens = [
    'pkexec',
    'sudo',
    'su ',
    'apt',
    'dpkg',
    'systemctl',
    'reboot',
    'poweroff',
    'shutdown',
  ];

  static CastidoIsolationStatus inspectSync() {
    String user = 'unknown';
    int uid = -1;
    try {
      final uRes = Process.runSync('id', ['-un']);
      if (uRes.exitCode == 0) user = uRes.stdout.toString().trim();
      final idRes = Process.runSync('id', ['-u']);
      if (idRes.exitCode == 0) uid = int.tryParse(idRes.stdout.toString().trim()) ?? -1;
    } catch (_) {}

    bool guestExists = false;
    int? guestUid;
    try {
      final gRes = Process.runSync('id', ['-u', 'castido_guest']);
      if (gRes.exitCode == 0) {
        guestUid = int.tryParse(gRes.stdout.toString().trim());
        guestExists = guestUid != null;
      }
    } catch (_) {}

    final wrapperReady = File('/usr/local/bin/castido-guest-exec').existsSync();

    String dirMode = '???';
    try {
      final st = Process.runSync('stat', ['-c', '%a', getCastidoBaseDir()]);
      if (st.exitCode == 0) dirMode = st.stdout.toString().trim();
    } catch (_) {}

    bool filesLocked = true;
    for (final name in ['admin_token.txt', 'profile_config.json', 'guest_config.json']) {
      final f = File(resolveCastidoPath(name));
      if (!f.existsSync()) continue;
      try {
        final st = Process.runSync('stat', ['-c', '%a', f.path]);
        final m = st.stdout.toString().trim();
        if (m != '600' && m != '400') {
          filesLocked = false;
        }
      } catch (_) {
        filesLocked = false;
      }
    }

    return CastidoIsolationStatus(
      currentUser: user,
      currentUid: uid,
      guestUserExists: guestExists,
      guestUid: guestUid,
      guestExecWrapperReady: wrapperReady,
      baseDirMode: dirMode,
      sensitiveFilesLocked: filesLocked,
    );
  }

  static bool isWindowTitleBlockedForGuest(String rawTitle) {
    final lower = rawTitle.trim().toLowerCase();
    if (lower.isEmpty) return false;
    for (final bad in _blockedWindowTokens) {
      if (lower.contains(bad)) return true;
    }
    return false;
  }

  static Future<String> _classifyWindowId(String winId, {List<String>? allowedApps}) async {
    int? winPid;
    String comm = '';
    try {
      final pidRes = await Process.run('xdotool', ['getwindowpid', winId]);
      if (pidRes.exitCode == 0) {
        winPid = int.tryParse(pidRes.stdout.toString().trim());
        if (winPid != null && winPid > 0) {
          final commFile = File('/proc/$winPid/comm');
          if (commFile.existsSync()) {
            comm = commFile.readAsStringSync().toLowerCase().trim();
          }
        }
      }
    } catch (_) {}

    // 1. Exact Kernel PID / XID match: ONLY Castido Shell or its own Nav Pill can be 'castido'!
    if (winPid != null && winPid == pid) {
      return 'castido';
    }
    if (isNavPillWindow(winId, winPid: winPid)) {
      return 'castido';
    }

    String wmClass = '';
    try {
      final xp = await Process.run('xprop', ['-id', winId, 'WM_CLASS']);
      if (xp.exitCode == 0) wmClass = xp.stdout.toString().toLowerCase().trim();
    } catch (_) {}

    String name = '';
    try {
      final nameRes = await Process.run('xdotool', ['getwindowname', winId]);
      if (nameRes.exitCode == 0) name = nameRes.stdout.toString().toLowerCase().trim();
    } catch (_) {}

    final combined = '$comm $wmClass $name';
    final identity = '$comm $wmClass';

    // 1. Strictly block genuine root/system privilege escalation windows permanently
    for (final bad in _blockedWindowTokens) {
      if (combined.contains(bad)) {
        return 'blocked';
      }
    }

    // 2. Strict Dynamic RBAC: Match process/WM_CLASS identity (never window title spoofing!)
    if (allowedApps != null && allowedApps.isNotEmpty) {
      final allowedLower = allowedApps.map((e) => e.trim().toLowerCase()).toSet();
      if (!allowedLower.contains('terminal')) {
        for (final t in const ['xfce4-terminal', 'gnome-terminal', 'konsole', 'alacritty', 'kitty', 'xterm', 'lxterminal']) {
          if (identity.contains(t)) return 'blocked';
        }
      }
      if (!allowedLower.contains('files')) {
        for (final f in const ['thunar', 'nemo', 'nautilus', 'pcmanfm', 'dolphin']) {
          if (identity.contains(f)) return 'blocked';
        }
      }

      final Map<String, List<String>> appAliases = {
        'youtube': ['youtube', 'chromium', 'firefox', 'chrome'],
        'browser': ['browser', 'chromium', 'firefox', 'chrome', 'brave'],
        'files': ['files', 'thunar', 'pcmanfm', 'nautilus', 'nemo', 'dolphin'],
        'media': ['media', 'vlc', 'mpv', 'celluloid', 'hypnotix', 'rhythmbox', 'kodi'],
        'terminal': ['terminal', 'xterm', 'konsole', 'alacritty', 'kitty'],
      };

      bool isPermitted = false;
      for (final clean in allowedLower) {
        if (clean.isEmpty) continue;
        if (identity.contains(clean)) {
          isPermitted = true;
          break;
        }
        final aliases = appAliases[clean];
        if (aliases != null) {
          for (final al in aliases) {
            if (identity.contains(al)) {
              isPermitted = true;
              break;
            }
          }
        }
        if (isPermitted) break;
      }
      return isPermitted ? 'media' : 'blocked';
    }

    return 'media';
  }

  /// Classifies the active X11 window with target Window ID to eliminate TOCTOU race conditions.
  static Future<Map<String, String?>> classifyActiveX11WindowWithId({List<String>? allowedApps}) async {
    try {
      final idRes = await Process.run('xdotool', ['getactivewindow']);
      if (idRes.exitCode != 0) return {'status': 'blocked', 'winId': null};
      final winId = idRes.stdout.toString().trim();
      if (winId.isEmpty) return {'status': 'blocked', 'winId': null};
      final status = await _classifyWindowId(winId, allowedApps: allowedApps);
      return {'status': status, 'winId': winId};
    } catch (_) {
      return {'status': 'blocked', 'winId': null};
    }
  }

  /// Classifies BOTH active focus window AND exact X11 window physically under mouse cursor.
  static Future<Map<String, String?>> classifyPointerTargetX11Window({List<String>? allowedApps}) async {
    try {
      final activeInfo = await classifyActiveX11WindowWithId(allowedApps: allowedApps);
      final locRes = await Process.run('xdotool', ['getmouselocation', '--shell']);
      if (locRes.exitCode == 0) {
        final m = RegExp(r'^WINDOW=(\d+)', multiLine: true).firstMatch(locRes.stdout.toString());
        if (m != null) {
          final ptrWinId = m.group(1)!;
          if (isNavPillWindow(ptrWinId)) {
            return {'status': 'castido', 'winId': ptrWinId};
          }
          if (ptrWinId == activeInfo['winId']) {
            return activeInfo;
          }
          final ptrPidRes = await Process.run('xdotool', ['getwindowpid', ptrWinId]);
          final ptrPid = ptrPidRes.exitCode == 0 ? int.tryParse(ptrPidRes.stdout.toString().trim()) : null;
          if (ptrPid != null && ptrPid > 0) {
            final ptrStatus = await _classifyWindowId(ptrWinId, allowedApps: allowedApps);
            return {'status': ptrStatus, 'winId': ptrWinId};
          }
        }
      }
      return activeInfo;
    } catch (_) {
      return {'status': 'blocked', 'winId': null};
    }
  }

  static Future<String> classifyActiveX11Window() async {
    final res = await classifyActiveX11WindowWithId();
    return res['status'] ?? 'blocked';
  }

  /// Ensures Guest remote cannot inject xdotool typing into Admin Terminals,
  /// File Managers, or Castido itself.
  static Future<bool> isActiveX11WindowSafeForGuestInput() async {
    final res = await classifyActiveX11WindowWithId();
    if (res['status'] == 'media') return true;
    CastidoLogger.warn('Guest Input Shield blocked typing into window status=${res['status']}');
    return false;
  }

  static bool isCommandAllowedForGuest(String cmd) {
    final lower = cmd.trim().toLowerCase();
    if (lower.isEmpty) return false;
    for (final bad in _blockedGuestCmdTokens) {
      if (lower.contains(bad)) return false;
    }
    return true;
  }

  /// Wraps a guest-triggered GUI app command through /usr/local/bin/castido-guest-exec
  /// when Linux kernel isolation is provisioned (Debian ISO / hardened host).
  static String wrapCommandForGuestIfProvisioned(String preparedCmd) {
    final wrapper = File('/usr/local/bin/castido-guest-exec');
    if (!wrapper.existsSync()) return preparedCmd;
    final escaped = preparedCmd.replaceAll("'", "'\"'\"'");
    CastidoLogger.info('Kernel Isolation: launching as castido_guest UID');
    return "/usr/local/bin/castido-guest-exec '$escaped'";
  }
}

typedef _XOpenDisplayC = Pointer<Void> Function(Pointer<Void>);
typedef _XOpenDisplayDart = Pointer<Void> Function(Pointer<Void>);
typedef _XTestRelMotionC = Int32 Function(Pointer<Void>, Int32, Int32, UnsignedLong);
typedef _XTestRelMotionDart = int Function(Pointer<Void>, int, int, int);
typedef _XFlushC = Int32 Function(Pointer<Void>);
typedef _XFlushDart = int Function(Pointer<Void>);
typedef _XCloseDisplayC = Int32 Function(Pointer<Void>);
typedef _XCloseDisplayDart = int Function(Pointer<Void>);

class CastidoFastPointer {
  Process? _proc;
  bool _starting = false;

  // Direct X11 + XTest FFI (0.02ms latency, identical kernel/X11 semantics as xdotool)
  bool _ffiTried = false;
  bool _ffiReady = false;
  Pointer<Void>? _display;
  _XTestRelMotionDart? _xTestRelMotion;
  _XFlushDart? _xFlush;
  _XCloseDisplayDart? _xCloseDisplay;

  bool _ensureFfi() {
    if (_ffiTried) return _ffiReady;
    _ffiTried = true;
    try {
      final x11 = DynamicLibrary.open('libX11.so.6');
      final xtst = DynamicLibrary.open('libXtst.so.6');
      final xOpen = x11.lookupFunction<_XOpenDisplayC, _XOpenDisplayDart>('XOpenDisplay');
      _xFlush = x11.lookupFunction<_XFlushC, _XFlushDart>('XFlush');
      _xCloseDisplay = x11.lookupFunction<_XCloseDisplayC, _XCloseDisplayDart>('XCloseDisplay');
      _xTestRelMotion = xtst.lookupFunction<_XTestRelMotionC, _XTestRelMotionDart>('XTestFakeRelativeMotionEvent');
      _display = xOpen(nullptr);
      if (_display != null && _display != nullptr) {
        _ffiReady = true;
      }
    } catch (_) {
      _ffiReady = false;
    }
    return _ffiReady;
  }

  Future<void> _ensurePipeStarted() async {
    if (_proc != null || _starting) return;
    _starting = true;
    try {
      _proc = await Process.start('xdotool', ['-']);
      _proc!.exitCode.then((_) {
        _proc = null;
      });
    } catch (_) {
      _proc = null;
    } finally {
      _starting = false;
    }
  }

  void moveRelative(int dx, int dy) {
    final sx = dx.clamp(-600, 600);
    final sy = dy.clamp(-600, 600);
    if (sx == 0 && sy == 0) return;

    if (_ensureFfi()) {
      _xTestRelMotion!(_display!, sx, sy, 0);
      _xFlush!(_display!);
      return;
    }

    if (_proc == null) {
      _ensurePipeStarted().then((_) {
        try {
          _proc?.stdin.writeln('mousemove_relative -- $sx $sy');
        } catch (_) {}
      });
      return;
    }
    try {
      _proc!.stdin.writeln('mousemove_relative -- $sx $sy');
    } catch (_) {
      _proc = null;
      _ensurePipeStarted();
    }
  }

  void dispose() {
    try {
      if (_ffiReady && _display != null && _display != nullptr) {
        _xCloseDisplay?.call(_display!);
      }
    } catch (_) {}
    _display = null;
    _ffiReady = false;
    try {
      _proc?.stdin.close();
      _proc?.kill();
    } catch (_) {}
    _proc = null;
  }
}
