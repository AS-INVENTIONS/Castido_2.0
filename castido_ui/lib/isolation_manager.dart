import 'dart:async';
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
  static const List<String> _blockedWindowTokens = [
    'terminal',
    'xterm',
    'konsole',
    'alacritty',
    'kitty',
    'tilix',
    'terminator',
    'urxvt',
    'rxvt',
    'qterminal',
    'st-256color',
    'thunar',
    'nemo',
    'nautilus',
    'pcmanfm',
    'dolphin',
    'synaptic',
    'gparted',
    'castido',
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
  ];

  static const List<String> _blockedGuestCmdTokens = [
    'terminal',
    'xterm',
    'konsole',
    'alacritty',
    'kitty',
    'pkexec',
    'sudo',
    'su ',
    'apt',
    'dpkg',
    'systemctl',
    'reboot',
    'poweroff',
    'shutdown',
    'thunar',
    'nemo',
    'nautilus',
    'pcmanfm',
    'xdg-open',
    'bash',
    'sh ',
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

  /// Classifies the active X11 window with target Window ID to eliminate TOCTOU race conditions.
  static Future<Map<String, String?>> classifyActiveX11WindowWithId() async {
    try {
      final idRes = await Process.run('xdotool', ['getactivewindow']);
      if (idRes.exitCode != 0) return {'status': 'blocked', 'winId': null};
      final winId = idRes.stdout.toString().trim();
      if (winId.isEmpty) return {'status': 'blocked', 'winId': null};

      final clsRes = await Process.run('xdotool', ['getwindowclassname', winId]);
      final nameRes = await Process.run('xdotool', ['getwindowname', winId]);
      final combined = '${clsRes.stdout} ${nameRes.stdout}'.toLowerCase();

      if (combined.contains('castido')) {
        return {'status': 'castido', 'winId': winId};
      }
      for (final bad in _blockedWindowTokens) {
        if (combined.contains(bad)) {
          return {'status': 'blocked', 'winId': winId};
        }
      }
      for (final good in _allowedGuestWindowTokens) {
        if (combined.contains(good)) {
          return {'status': 'media', 'winId': winId};
        }
      }
      return {'status': 'blocked', 'winId': winId};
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
    try {
      final idRes = await Process.run('xdotool', ['getactivewindow']);
      if (idRes.exitCode != 0) return false;
      final winId = idRes.stdout.toString().trim();
      if (winId.isEmpty) return false;

      final clsRes = await Process.run('xdotool', ['getwindowclassname', winId]);
      final nameRes = await Process.run('xdotool', ['getwindowname', winId]);
      final combined = '${clsRes.stdout} ${nameRes.stdout}'.toLowerCase();

      for (final bad in _blockedWindowTokens) {
        if (combined.contains(bad)) {
          CastidoLogger.warn('Guest Input Shield BLOCKED typing into protected window: $combined');
          return false;
        }
      }
      for (final good in _allowedGuestWindowTokens) {
        if (combined.contains(good)) {
          return true;
        }
      }
      CastidoLogger.warn('Guest Input Shield blocked unknown window class: $combined');
      return false;
    } catch (_) {
      return false;
    }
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

class CastidoFastPointer {
  Process? _proc;
  bool _starting = false;

  Future<void> _ensureStarted() async {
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
    if (_proc == null) {
      _ensureStarted().then((_) {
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
      _ensureStarted();
    }
  }

  void dispose() {
    try {
      _proc?.stdin.close();
      _proc?.kill();
    } catch (_) {}
    _proc = null;
  }
}
