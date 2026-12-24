import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'dev_server.dart';
import 'debug_console.dart';
import 'eval_canvas.dart';
import 'security_guard.dart';
import 'video_layer.dart';
import 'audio_engine.dart';
import 'theme_vault.dart';
import 'theme_installer.dart';
import 'guest_manager.dart';
import 'qr_showcase.dart';
import 'apps_manager.dart';
import 'profile_manager.dart';
import 'kiosk_tools.dart';
import 'isolation_manager.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cryptography/cryptography.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    MediaKit.ensureInitialized();
  } catch (e) {
    debugPrint('MediaKit init error: $e');
  }
  runApp(const CastidoOSApp());
}

class CastidoOSApp extends StatelessWidget {
  const CastidoOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Castido 2.0 - Universal OS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF030508),
      ),
      home: const CastidoHomeScreen(),
    );
  }
}

class CastidoHomeScreen extends StatefulWidget {
  const CastidoHomeScreen({super.key});

  @override
  State<CastidoHomeScreen> createState() => _CastidoHomeScreenState();
}

class _CastidoHomeScreenState extends State<CastidoHomeScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String _adminToken = "";
  String _toolHookToken = "";
  late final CastidoGuestManager _guestManager;
  late final CastidoProfileManager _profileManager;
  bool _showGuestQrPopup = false;
  bool _guestQrReadOnly = false;
  bool _showPairingQrPopup = false;
  Timer? _pairingTvRefreshTimer;
  String _consoleInitialTab = "console";
  late Timer _clockTimer;
  late CastidoDevServer _devServer;
  String _timeString = '';
  String _dateString = '';

  // Debug Console & Error Tracking
  bool _showDebugConsole = false;
  bool _consoleIsGuestMode = false;
  bool _showLiveLogs = false;
  String? _lastJsonError;
  int _logoTapCount = 0;
  DateTime _lastLogoTap = DateTime.now();

  // Engine Mode: "canvas" or "eval"
  String _engineMode = "canvas";
  String _evalScript = "";
  String _evalSearchQuery = "";
  int _evalSelectedIndex = 0;
  bool _showEvalSearchBar = false;
  final TextEditingController _evalSearchCtrl = TextEditingController();
  final FocusNode _evalSearchFocus = FocusNode();
  int _wifiSignal = -1; // -1=offline, 0..100=wifi %, 101=ethernet

  // Theme State
  String _themeName = "Default Canvas";
  Color _accentColor = const Color(0xFF00E5FF);

  // Background Primitive
  Color _bgColor = const Color(0xFF030508);
  List<Color> _gradientColors = [];
  String _gradientDirection = "vertical";
  String _bgImageUrl = "";
  String _bgVideoUrl = "";
  bool _bgVideoMuted = true;
  bool _bgVideoLoop = true;
  double _bgVideoOpacity = 1.0;
  String _bgVideoFit = "cover";
  bool _bgVideoHwAccel = false;
  late final CastidoAudioEngine _audioEngine;
  String _activeThemeId = "default";
  String _activeGuestPage = "guest_portal.html";
  String _activeThemeBaseDir = "";
  bool _activeThemeIsBuiltIn = true;
  String _startupSoundUrl = "";
  String _bgAudioUrl = "";
  double _bootSoundVolume = 0.50;
  bool _kioskAdShield = true;
  bool _kioskShortsAutoScroll = false;
  bool _isInitialBoot = true;
  bool _showBootSplash = true;
  late final AnimationController _bootSplashCtrl;
  bool _themeAudioMuted = false;
  bool _themeVideoPaused = false;
  bool _hasThemeAudio = false;
  bool _hasThemeVideo = false;
  List<Map<String, dynamic>> _themeSettingsSchema = [];
  Map<String, dynamic> _userPrefs = {};
  Timer? _previewCaptureTimer;
  String _manualWallpaperPath = "";
  Color? _sampledLogoBgColor;
  final GlobalKey _bgSampleKey = GlobalKey();
  String _lastSampledKey = "";
  Future<void> _volumeChain = Future.value();
  bool _showVolumeOsd = false;
  int _volumeOsdPercent = 50;
  bool _volumeOsdMuted = false;
  Timer? _volumeOsdTimer;
  String? _permissionDeniedMsg;
  Timer? _permissionDeniedTimer;
  DateTime _lastGuestPointerAt = DateTime.fromMillisecondsSinceEpoch(0);
  Size _lastScreenSize = const Size(1280, 720);
  // Auto-Hiding OS Navigation Pill (Designer customizable + Automatic OS Fallback)
  bool _navBarEnabled = true;
  String _navBarAnchor = 'bottom-center';
  String _navBarShape = 'pill';
  Color _navBarColor = const Color(0xDD0B1120);
  int _navBarAutoHideSec = 4;
  bool _navBarVisible = true;
  double _navBarProximity = 1.0;
  Timer? _navBarHideTimer;
  Process? _floatingNavProc;
  bool _floatingPillActive = false;
  String _lastNavPillJson = '';
  bool _showRecentWindows = false;
  int _recentSelectedIndex = 0;
  final ScrollController _recentScrollCtrl = ScrollController();
  bool _navBarTempHidden = false;
  List<Map<String, String>> _recentWindows = [];
  final CastidoFastPointer _fastPointer = CastidoFastPointer();
  static const String _defaultFixedWallpaperAsset = 'assets/images/wallpaper.png';
  static const String _defaultFixedWallpaperSha256 =
      'cb913d4a8648526e87cd66ec0d91ac23826d1716f38f4ee4783c924be3596ed6';
  Uint8List? _verifiedDefaultWallpaperBytes;
  bool _defaultWallpaperTampered = false;
  bool get _isDefaultWallpaperLocked =>
      _activeThemeId == 'default' ||
      _activeThemeId == 'builtin:asos_default.json' ||
      _themeName.trim().toLowerCase() == 'asos castido default';
  String _wallpaperFit = "cover";
  double _wallpaperAlignX = 0.0;
  double _wallpaperAlignY = 0.0;
  double _wallpaperZoom = 1.0;
  int _wallpaperCacheVersion = 0;

  // Native Canvas Overlays & Apps
  List<Map<String, dynamic>> _overlays = [];
  String _mathCurve = "horizontal";
  String _formulaX = "";
  String _formulaY = "";
  double _originX = 0.5;
  double _originY = 0.62;
  double _spacing = 120.0;
  double _focusedScale = 1.35;
  double _unfocusedScale = 0.85;
  double _unfocusedOpacity = 0.75;
  String _cardShape = "rounded";
  double _cardRadius = 16.0;
  String _cardBgMode = "default";
  String _iconTint = "none";
  double _iconOpacity = 1.0;
  List<Map<String, dynamic>> _apps = [];

  // Protected AS-INVENTIONS Logo HUD
  String _logoAnchor = "top-left";
  double _logoOpacity = 0.95;
  String _logoTint = "auto";

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _adminToken = _loadOrCreateAdminToken();
    _toolHookToken = _generateRandomToken(24);
    _guestManager = CastidoGuestManager();
    _profileManager = CastidoProfileManager();
    _profileManager.init().then((_) { if (mounted) setState(() {}); });
    _guestManager.init().then((_) { if (mounted) setState(() {}); });
    WidgetsBinding.instance.addObserver(this);
    _audioEngine = CastidoAudioEngine();
    _bootSplashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2750),
    );
    _bootSplashCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showBootSplash = false);
        _focusNode.requestFocus();
      }
    });
    _bootSplashCtrl.forward();
    _revealNavBar();
    _loadOsConfigSync();
    _loadActiveThemeMeta();
    _loadFallbackDefaults();
    _loadWallpaperConfig();
    _loadExternalJsonTheme();
    _verifyDefaultWallpaperIntegrity();
    _startDevServer();
    _updateWifiSignal();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _updateTime();
      if (timer.tick % 4 == 0) _updateWifiSignal();
    });
  }

  void _startDevServer() {
    _devServer = CastidoDevServer(
      port: 2026,
      getActiveThemeInfo: () => {'baseDir': _activeThemeBaseDir, 'guestPage': _activeGuestPage, 'wallpaperLocked': _isDefaultWallpaperLocked ? 'true' : 'false'},
      getStatus: () => {
        'status': 'ok',
        'mode': _engineMode,
        'themeName': _themeName,
        'lastError': _lastJsonError,
      },
      onApplyThemeJson: (rawJson) async {
        try {
          jsonDecode(rawJson);
          await File(resolveCastidoPath('theme.json')).writeAsString(rawJson);
          await _loadExternalJsonTheme();
          return null;
        } catch (e) {
          setState(() => _lastJsonError = e.toString());
          return e.toString();
        }
      },
      onApplyPreset: (presetFile) async {
        final f = File(resolveCastidoPath('themes/$presetFile'));
        if (await f.exists()) {
          await _setActiveThemeMeta('builtin:$presetFile', getCastidoBaseDir(), true);
          await File(resolveCastidoPath('theme.json')).writeAsString(await f.readAsString());
          await _loadExternalJsonTheme();
          return true;
        }
        return false;
      },
      onApplyWallpaperUrl: (url) async => await _applyWallpaperFromInput(url),
      onUploadWallpaperBytes: (bytes) async {
        if (_isDefaultWallpaperLocked) {
          _notify("Default UI Wallpaper is Fixed & Locked!");
          return;
        }
        final wpPath = resolveCastidoPath('cached_wallpaper.jpg');
        final wpFile = File(wpPath);
        await wpFile.writeAsBytes(bytes, flush: true);
        await FileImage(wpFile).evict();
        setState(() {
          _manualWallpaperPath = wpPath;
          _wallpaperCacheVersion++;
        });
        await _saveWallpaperConfig();
        _notify("Wallpaper Uploaded & Saved Offline!");
      },
      onAction: (action, cmd) {
        _handleOverlayAction({'action': action, 'command': cmd});
      },
      adminToken: _adminToken,
      toolHookToken: _toolHookToken,
      guestManager: _guestManager,
      profileManager: _profileManager,
      onActivateInstalledTheme: (entry) async {
        await _activateVaultOrPresetEntry(entry, closeConsole: false);
      },
      onGuestMouse: _handleGuestMouseInput,
      onGuestMouseFastMove: (dx, dy) {
        if (!(_showDebugConsole && !_consoleIsGuestMode) && !(_showGuestQrPopup && !_guestQrReadOnly) && !_showPairingQrPopup) {
          _fastPointer.moveRelative(dx, dy);
        }
      },
      onToolBus: _handleToolBusChannel,
      getStyledAppIconBytes: _getStyledAppIconBytes,
      onExecuteBatch: _executeActionBatch,
    );
    _devServer.start();
    _syncFloatingNavPillState();
    _startFloatingNavPill();
  }

  Future<void> _syncFloatingNavPillState() async {
    try {
      final payload = jsonEncode({
        'enabled': _navBarEnabled,
        'suppress': _showDebugConsole || _showBootSplash || _showRecentWindows,
        'anchor': _navBarAnchor,
        'shape': _navBarShape,
        'color': _colorHex(_navBarColor),
        'accent': _colorHex(_accentColor),
        'autoHideSeconds': _navBarAutoHideSec,
      });
      if (payload == _lastNavPillJson) return;
      _lastNavPillJson = payload;
      final f = File(resolveCastidoPath('nav_pill_state.json'));
      await f.writeAsString(payload);
    } catch (_) {}
  }

  File? _snapshotFileForWinId(String rawId) {
    final s = rawId.trim();
    if (s.isEmpty) return null;
    final int? decId = s.startsWith('0x') || s.startsWith('0X')
        ? int.tryParse(s.substring(2), radix: 16)
        : int.tryParse(s);
    if (decId == null || decId <= 0) return null;
    final f = File(resolveCastidoPath('recent_snaps/snap_$decId.png'));
    try {
      if (f.existsSync() && f.lengthSync() > 2048) return f;
    } catch (_) {}
    return null;
  }

  Future<void> _startFloatingNavPill() async {
    if (_floatingNavProc != null) return;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final cand1 = resolveCastidoPath('scripts/floating_nav_pill.py');
    final cand2 = '$exeDir/scripts/floating_nav_pill.py';
    final scriptPath = File(cand1).existsSync() ? cand1 : cand2;
    if (!File(scriptPath).existsSync()) {
      CastidoLogger.warn('Floating pill script not found: $cand1 | $cand2');
      return;
    }
    final statePath = resolveCastidoPath('nav_pill_state.json');
    final snapDir = resolveCastidoPath('recent_snaps');
    try { Directory(snapDir).createSync(recursive: true); } catch (_) {}
    try {
      final proc = await Process.start('python3', ['-u', scriptPath, statePath, '$pid', snapDir]);
      _floatingNavProc = proc;
      CastidoIsolationManager.navPillPid = proc.pid;
      proc.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((errLine) {
        if (errLine.trim().isNotEmpty) {
          CastidoLogger.warn('Floating pill stderr: $errLine');
        }
      });
      proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((raw) async {
        final cmd = raw.trim().toLowerCase();
        if (!mounted || cmd.isEmpty) return;
        if (cmd.startsWith('xid:')) {
          final xid = int.tryParse(cmd.substring(4).trim());
          if (xid != null && xid > 0) {
            CastidoIsolationManager.navPillWindowId = xid;
          }
          return;
        }
        if (cmd == 'ready') {
          CastidoLogger.info('Unified floating pill active (pid=${proc.pid})');
          if (!_floatingPillActive) {
            setState(() => _floatingPillActive = true);
          }
          return;
        }
        final fromGuest = _isRecentGuestPointer();
        if (cmd == 'back') {
          await _handleOsBackAction(asGuest: fromGuest);
        } else if (cmd == 'home') {
          await _bringCastidoHome();
        } else if (cmd == 'recent') {
          await _bringCastidoHome();
          if (mounted) await _openRecentSwitcher(asGuest: fromGuest);
        } else if (cmd == 'qr') {
          await _bringCastidoHome();
          if (!mounted) return;
          if (fromGuest) {
            if (!_guestManager.config.enabled || !_guestManager.config.allowShareQr) {
              _triggerPermissionDenied('Guest QR Sharing Disabled by TV Owner');
              return;
            }
            setState(() {
              _showRecentWindows = false;
              _showDebugConsole = false;
              _guestQrReadOnly = true;
              _showGuestQrPopup = true;
            });
          } else {
            _requestOpenConsole(tab: 'guest');
          }
        }
      });
      proc.exitCode.then((_) {
        if (identical(_floatingNavProc, proc)) {
          _floatingNavProc = null;
          CastidoIsolationManager.navPillPid = null;
          CastidoIsolationManager.navPillWindowId = null;
          if (mounted && _floatingPillActive) {
            setState(() => _floatingPillActive = false);
          } else {
            _floatingPillActive = false;
          }
        }
      });
    } catch (e) {
      CastidoLogger.warn('Floating nav pill skipped: $e');
    }
  }

  String _generateRandomToken(int len) {
    final rnd = math.Random.secure();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    return List.generate(len, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  String _loadOrCreateAdminToken() {
    try {
      final f = File(resolveCastidoPath('admin_token.txt'));
      if (f.existsSync()) {
        final t = f.readAsStringSync().trim();
        if (t.isNotEmpty) return t;
      }
      final rnd = math.Random.secure();
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      final token = List.generate(16, (_) => chars[rnd.nextInt(chars.length)]).join();
      f.writeAsStringSync(token);
      return token;
    } catch (_) {
      return 'CASTIDO-ADMIN';
    }
  }

  Future<void> _activateVaultOrPresetEntry(CastidoThemeEntry entry, {bool closeConsole = true}) async {
    final f = File(entry.themeJsonPath);
    if (await f.exists()) {
      await _setActiveThemeMeta(entry.id, entry.themeBaseDir, entry.isBuiltIn);
      await File(resolveCastidoPath('theme.json')).writeAsString(await f.readAsString());
      setState(() => _manualWallpaperPath = '');
      await _saveWallpaperConfig();
      await _loadExternalJsonTheme();
      if (closeConsole) {
        setState(() => _showDebugConsole = false);
        _focusNode.requestFocus();
      }
    }
  }

  void _loadFallbackDefaults() {
    _apps = [
      {'name': 'YouTube', 'icon': 'play', 'color': const Color(0xFFFF334B), 'cmd': 'chromium --kiosk https://youtube.com/tv'},
      {'name': 'Live TV', 'icon': 'tv', 'color': const Color(0xFF0091FF), 'cmd': ''},
      {'name': 'XINO 4.0', 'icon': 'robot', 'color': const Color(0xFF00F5D4), 'cmd': ''},
      {'name': 'Media', 'icon': 'movie', 'color': const Color(0xFFB5179E), 'cmd': 'mpv'},
      {'name': 'Settings', 'icon': 'settings', 'color': const Color(0xFFFFB703), 'cmd': ''},
    ];
  }

  Future<void> _autoCacheOfflineWallpaper(String url) async {
    try {
      final request = await HttpClient().getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode == 200) {
        final bytes = await response.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        if (bytes.isEmpty) return;
        final wpPath = resolveCastidoPath('cached_wallpaper.jpg');
        final wpFile = File(wpPath);
        await wpFile.writeAsBytes(bytes, flush: true);
        await FileImage(wpFile).evict();
        if (mounted) {
          setState(() {
            _bgImageUrl = wpPath;
            _wallpaperCacheVersion++;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _applyWallpaperFromInput(String input) async {
    if (_isDefaultWallpaperLocked) {
      _notify("Default UI Wallpaper is Fixed & Locked!");
      return;
    }
    if (input.startsWith('http')) {
      _notify("Downloading Wallpaper...");
      await _autoCacheOfflineWallpaper(input);
      final wpPath = resolveCastidoPath('cached_wallpaper.jpg');
      await FileImage(File(wpPath)).evict();
      setState(() {
        _manualWallpaperPath = wpPath;
        _wallpaperCacheVersion++;
      });
      await _saveWallpaperConfig();
      _notify("Wallpaper Saved Offline!");
    } else if (File(input).existsSync()) {
      await FileImage(File(input)).evict();
      setState(() {
        _manualWallpaperPath = input;
        _wallpaperCacheVersion++;
      });
      await _saveWallpaperConfig();
      _notify("Local Wallpaper Applied!");
    } else {
      _notify("Invalid URL or File Path!");
    }
  }

  Future<void> _loadExternalJsonTheme() async {
    try {
      final file = File(resolveCastidoPath('theme.json'));
      if (!await file.exists()) {
        File? metaSrc;
        if (_activeThemeId.startsWith('builtin:')) {
          metaSrc = File(resolveCastidoPath('themes/${_activeThemeId.substring(8)}'));
        } else if (_activeThemeId.startsWith('vault:') && _activeThemeBaseDir.isNotEmpty) {
          metaSrc = File('$_activeThemeBaseDir${Platform.pathSeparator}theme.json');
        }
        if (metaSrc != null && await metaSrc.exists()) {
          await file.writeAsString(await metaSrc.readAsString());
        }
      }
      if (await file.exists()) {
        final content = await file.readAsString();
        final dynamic data = jsonDecode(content);

        String loadedScript = data['script']?.toString() ?? '';
        final String scriptFile = data['scriptFile']?.toString() ?? '';
        if (loadedScript.isEmpty && scriptFile.isNotEmpty) {
          if (scriptFile.contains('..') || scriptFile.startsWith('/')) {
            throw Exception('Unsafe scriptFile path: $scriptFile');
          }
          final sFile = File(CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, scriptFile));
          if (await sFile.exists()) {
            loadedScript = await sFile.readAsString();
          } else {
            throw Exception('Script file not found: $scriptFile');
          }
        }

        setState(() {
          _lastJsonError = null;
          _themeName = data['themeName'] ?? _themeName;
          _accentColor = _parseColor(data['accentColor'], fallback: _accentColor);

          _evalScript = loadedScript;
          _evalSearchQuery = '';
          _evalSelectedIndex = 0;
          _engineMode = (data['mode'] == 'eval' || _evalScript.isNotEmpty) ? 'eval' : 'canvas';

          if (data['background'] == null) { _bgVideoUrl = ''; _bgImageUrl = ''; }
          if (data['background'] != null) {
            final bg = data['background'];
            _bgColor = _parseColor(bg['color'], fallback: _bgColor);
            final String imgInput = bg['image'] ?? '';
            if (imgInput.isNotEmpty) {
              if (imgInput.startsWith('http')) {
                final cachedPath = resolveCastidoPath('cached_wallpaper.jpg');
                if (File(cachedPath).existsSync()) _bgImageUrl = cachedPath;
                _autoCacheOfflineWallpaper(imgInput);
              } else {
                _bgImageUrl = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, imgInput);
              }
            } else {
              _bgImageUrl = '';
            }

            final String vidInput = (bg['video'] ?? (bg['type'] == 'video' ? (bg['source'] ?? bg['url'] ?? '') : '')).toString();
            if (vidInput.isNotEmpty) {
              _bgVideoUrl = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, vidInput);
              _bgVideoMuted = bg['muted'] ?? true;
              _bgVideoLoop = bg['loop'] ?? true;
              _bgVideoOpacity = ((bg['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
              _bgVideoFit = (bg['fit'] ?? 'cover').toString();
              _bgVideoHwAccel = bg['hwAccel'] ?? false;
            } else {
              _bgVideoUrl = '';
            }

            if (bg['gradientColors'] != null && (bg['gradientColors'] as List).isNotEmpty) {
              _gradientColors = (bg['gradientColors'] as List)
                  .map((c) => _parseColor(c, fallback: _bgColor))
                  .toList();
              _gradientDirection = bg['direction'] ?? 'vertical';
            } else {
              _gradientColors = [];
            }
          }

          if (_isDefaultWallpaperLocked) {
            _manualWallpaperPath = '';
            _bgImageUrl = _defaultFixedWallpaperAsset;
          }

          _overlays = data['overlays'] != null
              ? List<Map<String, dynamic>>.from(data['overlays'])
              : [];

          if (data['logo'] != null) {
            _logoAnchor = data['logo']['anchor'] ?? _logoAnchor;
            _logoTint = data['logo']['tint'] ?? _logoTint;
            double op = (data['logo']['opacity'] as num?)?.toDouble() ?? 0.92;
            _logoOpacity = op.clamp(0.80, 1.0);
          }

          // NavBar config (Reset to OS fallback defaults if theme omits it)
          _navBarEnabled = true;
          _navBarAnchor = 'bottom-center';
          _navBarShape = 'pill';
          _navBarColor = const Color(0xDD0B1120);
          _navBarAutoHideSec = 4;
          if (data['navBar'] is Map) {
            final nb = data['navBar'] as Map;
            _navBarEnabled = nb['enabled'] != false;
            _navBarAnchor = (nb['anchor'] ?? 'bottom-center').toString();
            _navBarShape = (nb['shape'] ?? 'pill').toString();
            if (nb['color'] != null) _navBarColor = _parseColor(nb['color'], fallback: const Color(0xDD0B1120));
            _navBarAutoHideSec = ((nb['autoHideSeconds'] as num?)?.toInt() ?? 4).clamp(0, 30);
          }
          _syncFloatingNavPillState();

          if (data['appsDeck'] != null) {
            final deck = data['appsDeck'];
            _mathCurve = deck['mathCurve'] ?? _mathCurve;
            _formulaX = deck['formulaX']?.toString() ?? '';
            _formulaY = deck['formulaY']?.toString() ?? '';
            _spacing = (deck['spacing'] as num?)?.toDouble() ?? _spacing;
            _focusedScale = (deck['focusedScale'] as num?)?.toDouble() ?? _focusedScale;
            _unfocusedScale = (deck['unfocusedScale'] as num?)?.toDouble() ?? _unfocusedScale;
            _unfocusedOpacity = (deck['unfocusedOpacity'] as num?)?.toDouble() ?? _unfocusedOpacity;
            _cardShape = deck['cardShape'] ?? _cardShape;
            _cardRadius = (deck['cardRadius'] as num?)?.toDouble() ?? _cardRadius;
            if (deck['origin'] != null) {
              _originX = _parsePercent(deck['origin']['x'], 0.5);
              _originY = _parsePercent(deck['origin']['y'], 0.62);
            }
            _cardBgMode = (deck['cardBg'] ?? 'default').toString().trim();
            _iconTint = (deck['iconTint'] ?? 'none').toString().trim();
            _iconOpacity = ((deck['iconOpacity'] as num?)?.toDouble() ?? 1.0).clamp(0.2, 1.0);
          } else {
            _cardBgMode = 'default';
            _iconTint = 'none';
            _iconOpacity = 1.0;
          }

          final bool themeShowInstallBadge = (data['showInstallBadge'] == true);
          if (data['apps'] != null) {
            _apps = (data['apps'] as List).whereType<Map>().map((app) {
              final String refId = (app['ref'] ?? '').toString().trim().toLowerCase();
              final Map<String, String>? reg = CastidoAppsManager.resolveRegistryRef(refId);

              // Anti-spoofing rule: built-in "ref" always uses OS Registry canonical metadata!
              if (reg != null) {
                final String regName = reg['name'] ?? refId;
                final String regIcon = reg['icon'] ?? 'apps';
                final String regCmd = reg['command'] ?? '';
                final String regPkg = reg['package'] ?? '';
                final String regType = reg['type'] ?? 'apt';
                final String regColor = reg['color'] ?? '';
                final String resolvedPath = _autoResolveBrandIcon(regName, regIcon, regCmd);
                final String regCat = (reg['category'] ?? '').trim();
                final bool regAllowReplace = (app['replaceIcon'] == false ||
                        app['allowIconReplace'] == false ||
                        app['keepIcon'] == true ||
                        app['lockIcon'] == true)
                    ? false
                    : regCat.isNotEmpty;
                final bool regAllowReplaceName = (app['replaceName'] == false ||
                        app['allowNameReplace'] == false ||
                        app['keepName'] == true ||
                        app['lockName'] == true)
                    ? false
                    : regCat.isNotEmpty;
                final bool regInstalled = regCmd.isNotEmpty &&
                    (regCmd.startsWith('__OPEN_') || regCmd.startsWith('http') || _isCommandInstalled(regCmd));
                return <String, dynamic>{
                  'ref': refId,
                  'type': regType,
                  'name': regName,
                  'originalName': regName,
                  'icon': regIcon,
                  'iconPath': resolvedPath,
                  'designerIconPath': resolvedPath,
                  'package': regPkg,
                  'category': regCat,
                  'replaceIcon': regAllowReplace,
                  'replaceName': regAllowReplaceName,
                  'showInstallBadge': (app['showInstallBadge'] ?? themeShowInstallBadge) == true,
                  'installed': regInstalled,
                  'color': _parseColor(regColor, fallback: _accentColor),
                  'cmd': regCmd,
                };
              }

              final String rawName = (app['name'] ?? 'App').toString();
              final String rawIcon = (app['icon'] ?? 'play').toString();
              final String rawCmd = (app['command'] ?? '').toString();
              final String rawCat = (app['category'] ?? '').toString().trim();
              final String rawImg = (app['iconImage'] ?? app['iconPath'] ?? '').toString().trim();
              String resolvedPath = '';
              if (rawImg.startsWith('http://') || rawImg.startsWith('https://')) {
                resolvedPath = rawImg;
              } else if (rawImg.isNotEmpty) {
                resolvedPath = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, rawImg);
              } else {
                resolvedPath = _autoResolveBrandIcon(rawName, rawIcon, rawCmd);
              }
              final String rawPkg = (app['packageName'] ?? app['package'] ?? '').toString().trim();
              final String? explicitPkg = CastidoAppsManager.sanitizePackageName(rawPkg);
              final String safePkg = explicitPkg ??
                  (rawCat.isEmpty ? (CastidoAppsManager.sanitizePackageName(rawName.split(' ').first) ?? '') : '');
              final String appType = (app['type'] ?? 'apt').toString().trim().toLowerCase();
              final bool replaceIcon = (app['replaceIcon'] == false ||
                      app['allowIconReplace'] == false ||
                      app['keepIcon'] == true ||
                      app['lockIcon'] == true)
                  ? false
                  : true;
              final bool replaceName = (app['replaceName'] == false ||
                      app['allowNameReplace'] == false ||
                      app['keepName'] == true ||
                      app['lockName'] == true)
                  ? false
                  : true;
              final bool showBadge = (app['showInstallBadge'] ?? themeShowInstallBadge) == true;
              final String checkCmd = rawCmd.isNotEmpty ? rawCmd : (rawCat.isEmpty ? safePkg : '');
              final bool isInstalled = checkCmd.startsWith('__OPEN_') || checkCmd.startsWith('http') || _isCommandInstalled(checkCmd);
              return <String, dynamic>{
                'ref': '',
                'type': appType,
                'name': rawName,
                'originalName': rawName,
                'icon': rawIcon,
                'iconPath': resolvedPath,
                'designerIconPath': resolvedPath,
                'package': safePkg,
                'category': rawCat,
                'replaceIcon': replaceIcon,
                'replaceName': replaceName,
                'showInstallBadge': showBadge,
                'installed': isInstalled,
                'color': _parseColor(app['color'], fallback: _accentColor),
                'cmd': rawCmd,
              };
            }).cast<Map<String, dynamic>>().toList();
          }

          final appsCfg = CastidoAppsManager.loadConfigSync();
          if (appsCfg.hiddenFromHome.isNotEmpty) {
            _apps.removeWhere((a) => appsCfg.hiddenFromHome.contains(a['name']));
          }
          for (final p in appsCfg.pinnedApps) {
            final pName = (p['name'] ?? '').toString();
            if (pName.isNotEmpty && !_apps.any((a) => a['name'] == pName)) {
              String pIconPath = (p['iconPath'] ?? '').toString().trim();
              if (pIconPath.isEmpty || !File(pIconPath).existsSync()) {
                pIconPath = _autoResolveBrandIcon(pName, (p['icon'] ?? '').toString(), (p['command'] ?? '').toString());
              }
              _apps.add({
                'name': pName,
                'icon': p['icon'] ?? 'apps',
                'iconPath': pIconPath,
                'designerIconPath': pIconPath,
                'package': (p['package'] ?? pName).toString().toLowerCase().trim(),
                'category': '',
                'replaceIcon': false,
                'showInstallBadge': false,
                'installed': true,
                'color': _accentColor,
                'cmd': p['command'] ?? '',
              });
            }
          }
          Future.microtask(_resolveMethod2CategoryApps);

          // Parse Theme Settings Schema & saved User Prefs
          final List<Map<String, dynamic>> parsedSchema = [];
          if (data['settings'] is List) {
            for (final s in (data['settings'] as List)) {
              if (s is Map) parsedSchema.add(Map<String, dynamic>.from(s));
            }
          }
          _themeSettingsSchema = parsedSchema;
          final rawGp = (data['guestPage'] ?? 'guest_portal.html').toString().trim();
          _activeGuestPage = (rawGp.isNotEmpty && !rawGp.contains('..') && !rawGp.startsWith('/'))
              ? rawGp
              : 'guest_portal.html';
          _userPrefs = CastidoThemeVault.loadUserPrefs(_activeThemeId);
          _themeAudioMuted = _userPrefs['_sys_audio_muted'] == true;
          _themeVideoPaused = _userPrefs['_sys_video_paused'] == true;

          // Parse Startup Sound & BG Audio
          String startSnd = '';
          double startVol = 0.7;
          if (data['startupSound'] is String && data['startupSound'].toString().isNotEmpty) {
            startSnd = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, data['startupSound']);
          } else if (data['startupSound'] is Map) {
            startSnd = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, (data['startupSound']['source'] ?? '').toString());
            startVol = ((data['startupSound']['volume'] as num?)?.toDouble() ?? 0.7).clamp(0.0, 1.0);
          }
          _startupSoundUrl = startSnd;

          String bgAud = '';
          double bgAudVol = 0.4;
          bool bgAudLoop = true;
          if (data['bgAudio'] is String && data['bgAudio'].toString().isNotEmpty) {
            bgAud = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, data['bgAudio']);
          } else if (data['bgAudio'] is Map) {
            bgAud = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, (data['bgAudio']['source'] ?? '').toString());
            bgAudVol = ((data['bgAudio']['volume'] as num?)?.toDouble() ?? 0.4).clamp(0.0, 1.0);
            bgAudLoop = data['bgAudio']['loop'] ?? true;
          }
          _bgAudioUrl = bgAud;

          // Capability-Aware detection (Zero Dead Buttons!)
          final bool overlayHasVid = _overlays.any((o) => o['type'] == 'video' || o['type'] == 'video_player');
          final bool overlayHasAud = _overlays.any((o) => (o['type'] == 'video' || o['type'] == 'video_player') && o['muted'] == false);
          _hasThemeVideo = _bgVideoUrl.isNotEmpty || overlayHasVid;
          _hasThemeAudio = _startupSoundUrl.isNotEmpty || _bgAudioUrl.isNotEmpty || (_bgVideoUrl.isNotEmpty && !_bgVideoMuted) || overlayHasAud;

          _selectedIndex = 0;

          // Start audio according to user mute pref & Boot Sound slider
          _audioEngine.isMuted = _themeAudioMuted;
          _audioEngine.stopStartupSound();
          if (_isInitialBoot) {
            _isInitialBoot = false;
            if (_bootSoundVolume > 0.005 && !_themeAudioMuted) {
              if (_startupSoundUrl.isNotEmpty) {
                _audioEngine.playStartupSound(_startupSoundUrl, volume: _bootSoundVolume);
              } else {
                final chime = _resolveBundledAssetPath('assets/audio/boot_chime.wav');
                if (chime.isNotEmpty) {
                  _audioEngine.playStartupSound(chime, volume: _bootSoundVolume);
                }
              }
            }
          } else if (_startupSoundUrl.isNotEmpty && !_themeAudioMuted) {
            _audioEngine.playStartupSound(_startupSoundUrl, volume: startVol);
          }
          if (_bgAudioUrl.isNotEmpty) {
            _audioEngine.setBgAudio(_bgAudioUrl, volume: bgAudVol, loop: bgAudLoop);
          } else {
            _audioEngine.stopBgAudio();
          }
        });

        _schedulePreviewAutoCapture();
        _notify("Theme '$_themeName' [$_engineMode mode] Active!");
      }
    } catch (e) {
      setState(() => _lastJsonError = e.toString());
      _notify("JSON/Script Error! Triple-Click Logo for Debug Console");
    }
    if (_isInitialBoot) {
      _isInitialBoot = false;
      if (_bootSoundVolume > 0.005 && !_themeAudioMuted) {
        final chime = _resolveBundledAssetPath('assets/audio/boot_chime.wav');
        if (chime.isNotEmpty) {
          _audioEngine.playStartupSound(chime, volume: _bootSoundVolume);
        }
      }
    }
  }

  double _parsePercent(dynamic val, double fallback) {
    if (val == null) return fallback;
    if (val is num) return val.toDouble();
    if (val is String && val.endsWith('%')) {
      return (double.tryParse(val.replaceAll('%', '').trim()) ?? (fallback * 100)) / 100.0;
    }
    return double.tryParse(val.toString()) ?? fallback;
  }

  double _parseCoordinate(dynamic val, double maxDimension) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String && val.endsWith('%')) {
      final p = double.tryParse(val.replaceAll('%', '').trim()) ?? 0.0;
      return (p / 100.0) * maxDimension;
    }
    return double.tryParse(val.toString()) ?? 0.0;
  }

  Color _parseColor(dynamic hex, {Color fallback = const Color(0xFF00E5FF)}) {
    if (hex == null) return fallback;
    try {
      String str = hex.toString().replaceFirst('#', '');
      if (str.length == 6) str = 'FF$str';
      return Color(int.parse('0x$str'));
    } catch (_) {
      return fallback;
    }
  }

  void _safeRunShell(String cmd, {bool pauseMedia = false, bool asGuest = false}) {
    if (cmd.trim().isEmpty) return;
    if (!CastidoSecurityGuard.isShellCommandSafe(cmd)) {
      _notify("Blocked Unsafe Shell Command!");
      return;
    }
    if (asGuest && !CastidoIsolationManager.isCommandAllowedForGuest(cmd)) {
      CastidoLogger.warn('Security: Blocked guest launch of restricted command: $cmd');
      _triggerPermissionDenied("Restricted Admin App / System Command");
      return;
    }
    String prepared = CastidoKioskTools.prepareCommand(
      cmd,
      adShield: _kioskAdShield,
      shortsAutoScroll: _kioskShortsAutoScroll,
      toolHookToken: _toolHookToken,
      serverPort: _devServer.port,
    );
    if (asGuest) {
      if (prepared.contains('||')) {
        for (final part in prepared.split('||')) {
          final t = part.trim();
          if (t.isNotEmpty && _isCommandInstalled(t)) {
            prepared = t;
            break;
          }
        }
      }
      prepared = CastidoIsolationManager.wrapCommandForGuestIfProvisioned(prepared);
    }
    if (pauseMedia) {
      _audioEngine.pauseForAppLaunch();
    }
    CastidoAppsManager.recordAppUsage(execCmd: cmd);
    Process.start('bash', ['-c', prepared], mode: ProcessStartMode.detached);
  }

  void _handleOverlayAction(Map<String, dynamic> overlay, {bool asGuest = false}) {
    final action = overlay['action']?.toString().toLowerCase();
    final cmd = overlay['command'] ?? overlay['cmd'];

    if (action == 'batch') {
      dynamic rawSegs = overlay['segments'] ?? cmd;
      List<dynamic>? segs;
      if (rawSegs is List) {
        segs = rawSegs;
      } else if (rawSegs is String && rawSegs.trim().startsWith('[')) {
        try {
          final decoded = jsonDecode(rawSegs);
          if (decoded is List) segs = decoded;
        } catch (_) {}
      }
      if (segs != null) {
        _executeActionBatch(segs, asGuest);
      }
      return;
    }

    if (action != null && action.startsWith('guest_dpad_')) {
      _lastGuestPointerAt = DateTime.now();
      final dir = action.substring('guest_dpad_'.length);
      if (dir == 'up' || dir == 'left') {
        _rotate(-1);
      } else if (dir == 'down' || dir == 'right') {
        _rotate(1);
      } else if (dir == 'select') {
        if (_engineMode == 'eval') {
          _launchEvalSelected(asGuest: true);
        } else if (_apps.isNotEmpty) {
          _launchApp(_apps[_selectedIndex], asGuest: true);
        }
      } else if (dir == 'home') {
        _bringCastidoHome();
      } else if (dir == 'back') {
        _handleOsBackAction(asGuest: true);
      }
      return;
    }
    if (action == 'prev' || action == 'up' || action == 'left' || action == 'navigate_prev') {
      _rotate(-1);
    } else if (action == 'next' || action == 'down' || action == 'right' || action == 'navigate_next') {
      _rotate(1);
    } else if (action == 'select' || action == 'enter' || action == 'launch') {
      if (_apps.isNotEmpty) _launchApp(_apps[_selectedIndex]);
    } else if (action == 'reload') {
      _loadExternalJsonTheme();
    } else if (action == 'debug' || action == 'open_tab') {
      final reqTab = (cmd ?? '').toString().trim().toLowerCase();
      final targetTab = const {'console', 'themes', 'ui_manager', 'apps', 'settings', 'guest', 'profile', 'logs'}.contains(reqTab)
          ? (reqTab == 'themes' ? 'ui_manager' : reqTab)
          : (reqTab.isNotEmpty ? reqTab : 'console');
      _requestOpenConsole(tab: targetTab, asGuest: asGuest || _isRecentGuestPointer());
      return;
    } else if (action != null && action.startsWith('guest_key_')) {
      _lastGuestPointerAt = DateTime.now();
      if (!_guestManager.config.enabled || !_guestManager.config.allowKeyboard || (_showDebugConsole && !_consoleIsGuestMode) || _showGuestQrPopup || _showPairingQrPopup) {
        CastidoLogger.warn('Guest Input Shield: blocked key injection while console/popup open or guest disabled');
        return;
      }
      final kind = action.substring('guest_key_'.length);
      final val = (cmd ?? '').toString();
      CastidoIsolationManager.classifyActiveX11WindowWithId(allowedApps: _guestManager.config.allowedApps).then((winInfo) {
        if (!mounted) return;
        final winClass = winInfo['status'] ?? 'blocked';
        final targetWinId = winInfo['winId'];
        if (winClass == 'blocked') {
          _triggerPermissionDenied('Guest Typing Blocked on Admin Terminal / Window');
          return;
        }
        if (winClass == 'castido') {
          setState(() {
            if (kind == 'text') {
              _evalSearchCtrl.text = val;
              _evalSearchQuery = val;
              if (_engineMode == 'eval') _evalSelectedIndex = 0;
            } else if (kind == 'backspace') {
              if (_evalSearchCtrl.text.isNotEmpty) {
                _evalSearchCtrl.text = _evalSearchCtrl.text.substring(0, _evalSearchCtrl.text.length - 1);
              }
              if (_evalSearchQuery.isNotEmpty) {
                _evalSearchQuery = _evalSearchQuery.substring(0, _evalSearchQuery.length - 1);
              }
            } else if (kind == 'clear') {
              _evalSearchCtrl.clear();
              _evalSearchQuery = '';
            } else if (kind == 'enter') {
              if (_showEvalSearchBar) {
                _showEvalSearchBar = false;
                _focusNode.requestFocus();
              } else if (_engineMode == 'eval' && !_showDebugConsole) {
                _launchEvalSelected(asGuest: true);
              } else if (_engineMode == 'canvas' && !_showDebugConsole && _apps.isNotEmpty) {
                _launchApp(_apps[_selectedIndex], asGuest: true);
              }
            }
          });
          return;
        }
        // winClass == 'media': forward live keystrokes directly to the permitted app's active focused element!
        if (kind == 'text' && val.isNotEmpty) {
          final safe = val.replaceAll(RegExp(r"[\x00-\x1F\x7F]"), '');
          if (safe.isNotEmpty) {
            Process.start('xdotool', ['type', '--clearmodifiers', '--', safe]);
          }
        } else if (kind == 'backspace') {
          Process.start('xdotool', ['key', '--clearmodifiers', 'BackSpace']);
        } else if (kind == 'enter') {
          Process.start('xdotool', ['key', '--clearmodifiers', 'Return']);
        } else if (kind == 'send' && val.isNotEmpty) {
          final safe = val.replaceAll(RegExp(r"[\x00-\x1F\x7F]"), '');
          if (safe.isNotEmpty) {
            Process.start('xdotool', ['type', '--clearmodifiers', '--', safe]);
          }
        }
      });
      return;
    } else if (action == 'focus_search') {
      setState(() {
        _showEvalSearchBar = true;
        _evalSearchCtrl.text = _evalSearchQuery;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _evalSearchFocus.requestFocus();
      });
      return;
    } else if (action == 'vol_up' || action == 'vol_down' || action == 'vol_mute') {
      _handleVolumeAction(action!);
      return;
    } else if (action == 'reboot') {
      _safeRunShell('systemctl reboot || reboot');
      _notify("Rebooting Castido OS...");
      return;
    } else if (action == 'power_off') {
      _safeRunShell('systemctl poweroff || poweroff');
      _notify("Shutting Down Castido OS...");
      return;
    } else if (action == 'launch_cmd') {
      if (cmd != null && cmd.toString().trim().isNotEmpty) {
        _safeRunShell(cmd.toString(), pauseMedia: true);
        _notify("Launching...");
      } else {
        _notify("No command configured for this item.");
      }
      return;
    }

    if (cmd != null && cmd.toString().trim().isNotEmpty) {
      _safeRunShell(cmd.toString());
      _notify("Executed: $cmd");
    }
  }

  void _updateTime() {
    final now = DateTime.now();
    setState(() {
      _timeString =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";
      _dateString = "${now.day}/${now.month}/${now.year}";
    });
  }

  @override
  void dispose() {
    _bootSplashCtrl.dispose();
    _clockTimer.cancel();
    _volumeOsdTimer?.cancel();
    _permissionDeniedTimer?.cancel();
    _navBarHideTimer?.cancel();
    _previewCaptureTimer?.cancel();
    _pairingTvRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    try { _floatingNavProc?.kill(); } catch (_) {}
    _floatingNavProc = null;
    _recentScrollCtrl.dispose();
    _fastPointer.dispose();
    _audioEngine.dispose();
    _devServer.stop();
    _focusNode.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _buildEvalVisibleEntries() {
    final q = _evalSearchQuery.trim().toLowerCase();
    final List<Map<String, dynamic>> list = [];
    if (q.isEmpty || 'apps'.contains(q)) {
      list.add({'name': 'Apps', 'cmd': '__OPEN_APPS__'});
    }
    for (final a in _apps) {
      final n = (a['name'] ?? '').toString().toLowerCase();
      if (q.isEmpty || n.contains(q)) {
        list.add(a);
      }
    }
    if (q.isEmpty) {
      list.add({'name': 'Add', 'cmd': '__OPEN_APPS__'});
    }
    return list;
  }

  void _launchEvalSelected({bool asGuest = false}) {
    final entries = _buildEvalVisibleEntries();
    if (entries.isEmpty) return;
    final idx = _evalSelectedIndex % entries.length;
    _launchApp(entries[idx], asGuest: asGuest);
  }

  void _rotate(int delta) {
    if (_engineMode == 'eval') {
      final total = _buildEvalVisibleEntries().length;
      if (total <= 0) return;
      setState(() {
        _evalSelectedIndex = (_evalSelectedIndex + delta) % total;
        if (_evalSelectedIndex < 0) _evalSelectedIndex += total;
      });
      return;
    }
    if (_apps.isEmpty) return;
    setState(() {
      _selectedIndex = (_selectedIndex + delta) % _apps.length;
      if (_selectedIndex < 0) _selectedIndex += _apps.length;
    });
  }

  Future<void> _loadWallpaperConfig() async {
    try {
      final cfgFile = File(resolveCastidoPath('wallpaper_config.json'));
      if (await cfgFile.exists()) {
        final cfg = jsonDecode(await cfgFile.readAsString());
        if (mounted) {
          setState(() {
            _manualWallpaperPath = cfg['path']?.toString() ?? '';
            _wallpaperFit = cfg['fit']?.toString() ?? 'cover';
            _wallpaperAlignX = (cfg['alignX'] as num?)?.toDouble() ?? 0.0;
            _wallpaperAlignY = (cfg['alignY'] as num?)?.toDouble() ?? 0.0;
            _wallpaperZoom = (cfg['zoom'] as num?)?.toDouble() ?? 1.0;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveWallpaperConfig() async {
    try {
      final cfgFile = File(resolveCastidoPath('wallpaper_config.json'));
      await cfgFile.writeAsString(jsonEncode({
        'path': _manualWallpaperPath,
        'fit': _wallpaperFit,
        'alignX': _wallpaperAlignX,
        'alignY': _wallpaperAlignY,
        'zoom': _wallpaperZoom,
      }));
    } catch (_) {}
  }

  Future<void> _verifyDefaultWallpaperIntegrity() async {
    try {
      final data = await rootBundle.load(_defaultFixedWallpaperAsset);
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final digest = await Sha256().hash(bytes);
      final hex = digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (hex == _defaultFixedWallpaperSha256) {
        if (mounted) {
          setState(() {
            _verifiedDefaultWallpaperBytes = bytes;
            _defaultWallpaperTampered = false;
          });
        }
      } else {
        CastidoLogger.warn('SECURITY ALERT: Default wallpaper SHA-256 mismatch! Got: $hex');
        if (mounted) {
          setState(() {
            _verifiedDefaultWallpaperBytes = null;
            _defaultWallpaperTampered = true;
          });
          _notify("SECURITY ALERT: Default wallpaper integrity failed!");
        }
      }
    } catch (e) {
      CastidoLogger.warn('SECURITY ALERT: Failed to verify default wallpaper: $e');
      if (mounted) {
        setState(() {
          _verifiedDefaultWallpaperBytes = null;
          _defaultWallpaperTampered = true;
        });
      }
    }
  }

  Widget _buildWallpaperLayer(String activeBgImg) {
    final bool locked = _isDefaultWallpaperLocked;
    if (locked) {
      if (_defaultWallpaperTampered || _verifiedDefaultWallpaperBytes == null) {
        return const Positioned.fill(child: ColoredBox(color: Color(0xFF040814)));
      }
      return Positioned.fill(
        child: Image.memory(
          _verifiedDefaultWallpaperBytes!,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
        ),
      );
    }
    final String resolvedImg = activeBgImg;
    if (resolvedImg.isEmpty) return const SizedBox.shrink();
    final BoxFit fit = _wallpaperFit == 'contain'
        ? BoxFit.contain
        : (_wallpaperFit == 'fill' ? BoxFit.fill : BoxFit.cover);
    final Alignment align = Alignment(_wallpaperAlignX, _wallpaperAlignY);
    final double zoom = _wallpaperZoom;
    Widget imgWidget;
    if (resolvedImg.startsWith('http')) {
      imgWidget = Image.network(
        resolvedImg,
        fit: fit,
        alignment: align,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else if (resolvedImg.startsWith('assets/') || !File(resolvedImg).existsSync()) {
      imgWidget = Image.asset(
        resolvedImg,
        fit: fit,
        alignment: align,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else if (File(resolvedImg).existsSync()) {
      imgWidget = Image.file(
        File(resolvedImg),
        key: ValueKey('wp_${resolvedImg}_$_wallpaperCacheVersion'),
        fit: fit,
        alignment: align,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: ClipRect(
        child: Transform.scale(
          scale: zoom,
          alignment: align,
          child: imgWidget,
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _audioEngine.pauseForAppLaunch();
    } else if (state == AppLifecycleState.resumed) {
      _audioEngine.resumeAfterApp();
    }
  }

  void _loadOsConfigSync() {
    try {
      final f = File(resolveCastidoPath('os_config.json'));
      if (f.existsSync()) {
        final d = jsonDecode(f.readAsStringSync());
        if (d is Map) {
          if (d['bootSoundVolume'] is num) {
            _bootSoundVolume = (d['bootSoundVolume'] as num).toDouble().clamp(0.0, 1.0);
          }
          if (d['kioskAdShield'] is bool) {
            _kioskAdShield = d['kioskAdShield'] as bool;
          }
          if (d['kioskShortsAutoScroll'] is bool) {
            _kioskShortsAutoScroll = d['kioskShortsAutoScroll'] as bool;
          }
        }
      }
    } catch (_) {}
    try {
      CastidoKioskTools.syncExtensionFiles(
        adShield: _kioskAdShield,
        shortsAutoScroll: _kioskShortsAutoScroll,
        toolHookToken: _toolHookToken,
      );
    } catch (_) {}
  }

  Future<void> _saveOsConfig() async {
    try {
      await File(resolveCastidoPath('os_config.json')).writeAsString(jsonEncode({
        'bootSoundVolume': _bootSoundVolume,
        'kioskAdShield': _kioskAdShield,
        'kioskShortsAutoScroll': _kioskShortsAutoScroll,
      }));
    } catch (_) {}
  }

  String _resolveBundledAssetPath(String relAsset) {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      resolveCastidoPath('data/flutter_assets/$relAsset'),
      resolveCastidoPath(relAsset),
      '$exeDir/data/flutter_assets/$relAsset',
    ];
    for (final p in candidates) {
      if (File(p).existsSync()) return p;
    }
    return '';
  }

  void _loadActiveThemeMeta() {
    try {
      final f = File(resolveCastidoPath('active_theme_meta.json'));
      if (f.existsSync()) {
        final d = jsonDecode(f.readAsStringSync());
        _activeThemeId = (d['id'] ?? 'default').toString();
        _activeThemeBaseDir = (d['baseDir'] ?? getCastidoBaseDir()).toString();
        _activeThemeIsBuiltIn = d['isBuiltIn'] ?? true;
        return;
      }
    } catch (_) {}
    _activeThemeId = 'default';
    _activeThemeBaseDir = getCastidoBaseDir();
    _activeThemeIsBuiltIn = true;
  }

  Future<void> _setActiveThemeMeta(String id, String baseDir, bool isBuiltIn) async {
    _activeThemeId = id;
    _activeThemeBaseDir = baseDir;
    _activeThemeIsBuiltIn = isBuiltIn;
    try {
      await File(resolveCastidoPath('active_theme_meta.json')).writeAsString(jsonEncode({
        'id': id,
        'baseDir': baseDir,
        'isBuiltIn': isBuiltIn,
      }));
    } catch (_) {}
  }

  void _schedulePreviewAutoCapture({int attempt = 0}) {
    _previewCaptureTimer?.cancel();
    final savePath = CastidoThemeVault.getPreviewSavePath(_activeThemeId, _activeThemeBaseDir, _activeThemeIsBuiltIn);
    if (File(savePath).existsSync()) return;

    final delayMs = attempt == 0 ? 2800 : 1500;
    _previewCaptureTimer = Timer(Duration(milliseconds: delayMs), () async {
      if (!mounted) return;
      if (_showDebugConsole) {
        if (attempt < 4) _schedulePreviewAutoCapture(attempt: attempt + 1);
        return;
      }
      try {
        final ctx = _bgSampleKey.currentContext;
        final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
        if (ctx == null || boundary == null || boundary.debugNeedsPaint) {
          if (attempt < 4) _schedulePreviewAutoCapture(attempt: attempt + 1);
          return;
        }
        final ui.Image img = await boundary.toImage(pixelRatio: 0.30);
        final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        if (byteData != null) {
          await File(savePath).writeAsBytes(byteData.buffer.asUint8List());
          CastidoLogger.success('Preview auto-captured: $savePath');
        }
      } catch (_) {
        if (attempt < 4) _schedulePreviewAutoCapture(attempt: attempt + 1);
      }
    });
  }

  void _scheduleRenderedBgSample(String activeBgImg) {
    final gradKey = _gradientColors.map((c) => c.value).join(',');
    final sig =
        '$_themeName|${_bgColor.value}|$gradKey|$_gradientDirection|$activeBgImg|$_logoAnchor|$_wallpaperFit|${_wallpaperAlignX.toStringAsFixed(2)}|${_wallpaperAlignY.toStringAsFixed(2)}|${_wallpaperZoom.toStringAsFixed(2)}|${_overlays.length}';
    if (sig == _lastSampledKey) return;
    _lastSampledKey = sig;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _captureLogoRegionColor(sig);
      if (activeBgImg.startsWith('http')) {
        await Future.delayed(const Duration(milliseconds: 500));
        await _captureLogoRegionColor(sig);
      }
    });
  }

  Future<void> _captureLogoRegionColor(String expectedSig) async {
    try {
      if (!mounted || _lastSampledKey != expectedSig) return;
      final ctx = _bgSampleKey.currentContext;
      if (ctx == null) return;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      if (boundary.debugNeedsPaint) {
        await Future.delayed(const Duration(milliseconds: 80));
        if (!mounted || _lastSampledKey != expectedSig) return;
      }

      final ui.Image img = await boundary.toImage(pixelRatio: 0.05);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final int w = img.width;
      final int h = img.height;
      img.dispose();
      if (byteData == null || w == 0 || h == 0) return;

      int x0, x1, y0, y1;
      switch (_logoAnchor) {
        case 'top-right':
          x0 = (w * 0.72).toInt(); x1 = w; y0 = 0; y1 = math.max(1, (h * 0.24).toInt());
          break;
        case 'bottom-left':
          x0 = 0; x1 = math.max(1, (w * 0.28).toInt()); y0 = (h * 0.76).toInt(); y1 = h;
          break;
        case 'bottom-right':
          x0 = (w * 0.72).toInt(); x1 = w; y0 = (h * 0.76).toInt(); y1 = h;
          break;
        case 'center':
          x0 = (w * 0.35).toInt(); x1 = math.max(1, (w * 0.65).toInt()); y0 = 0; y1 = math.max(1, (h * 0.24).toInt());
          break;
        case 'top-left':
        default:
          x0 = 0; x1 = math.max(1, (w * 0.28).toInt()); y0 = 0; y1 = math.max(1, (h * 0.24).toInt());
          break;
      }

      int rSum = 0, gSum = 0, bSum = 0, count = 0;
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          final idx = (y * w + x) * 4;
          rSum += byteData.getUint8(idx);
          gSum += byteData.getUint8(idx + 1);
          bSum += byteData.getUint8(idx + 2);
          count++;
        }
      }
      if (count == 0) return;
      final sampled = Color.fromARGB(255, rSum ~/ count, gSum ~/ count, bSum ~/ count);
      if (mounted && _lastSampledKey == expectedSig) {
        setState(() => _sampledLogoBgColor = sampled);
      }
    } catch (_) {}
  }

  double _contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }

  void _handleVolumeAction(String action) {
    _volumeChain = _volumeChain.then((_) => _runVolumeStep(action));
  }

  Future<void> _runVolumeStep(String action) async {
    String script;
    if (action == 'vol_up') {
      script =
          "cur=\$(pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1 | tr -d '%'); "
          "if [ -n \"\$cur\" ]; then nxt=\$((cur + 5)); [ \"\$nxt\" -gt 120 ] && nxt=120; pactl set-sink-volume @DEFAULT_SINK@ \"\${nxt}%\"; fi; "
          "pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1";
    } else if (action == 'vol_down') {
      script =
          "pactl set-sink-volume @DEFAULT_SINK@ -5% && "
          "pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1";
    } else {
      script =
          "pactl set-sink-mute @DEFAULT_SINK@ toggle && "
          "pactl get-sink-mute @DEFAULT_SINK@";
    }

    try {
      final res = await Process.run('bash', ['-c', script]);
      final out = res.stdout.toString().trim();
      if (res.exitCode == 0 && out.isNotEmpty) {
        if (mounted) {
          setState(() {
            _showVolumeOsd = true;
            if (out.contains('yes')) {
              _volumeOsdMuted = true;
            } else if (out.contains('no')) {
              _volumeOsdMuted = false;
            } else {
              _volumeOsdMuted = false;
              _volumeOsdPercent = int.tryParse(out.replaceAll('%', '').trim()) ?? _volumeOsdPercent;
            }
          });
          _volumeOsdTimer?.cancel();
          _volumeOsdTimer = Timer(const Duration(milliseconds: 1600), () {
            if (mounted) setState(() => _showVolumeOsd = false);
          });
        }
        CastidoLogger.info("Audio: $out");
      } else {
        CastidoLogger.warn("Audio command failed: ${res.stderr}");
      }
    } catch (e) {
      CastidoLogger.error("Audio error: $e");
    }
  }

  Future<void> _requestOpenConsole({
    String tab = 'console',
    bool asGuest = false,
    bool forceAdmin = false,
    bool requirePasswordUnlock = false,
  }) async {
    final bool guestTrigger = !forceAdmin && !requirePasswordUnlock && (asGuest || _isRecentGuestPointer());
    if (guestTrigger) {
      final norm = tab.trim().toLowerCase();
      if (const {'console', 'guest', 'profile', 'logs'}.contains(norm)) {
        _triggerPermissionDenied('Admin Console Locked for Guests');
        return;
      }
      if ((norm == 'ui_manager' || norm == 'themes') && !_guestManager.config.allowThemes) {
        _triggerPermissionDenied('Theme Switching Disabled for Guests');
        return;
      }
      setState(() {
        _consoleIsGuestMode = true;
        _consoleInitialTab = norm == 'themes' ? 'ui_manager' : norm;
        _showDebugConsole = true;
      });
      return;
    }

    if (requirePasswordUnlock && !_profileManager.hasAdminPassword) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return AlertDialog(
            backgroundColor: const Color(0xFF0B1120),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: _accentColor.withOpacity(0.6)),
            ),
            title: Row(
              children: [
                Icon(Icons.admin_panel_settings_rounded, color: _accentColor),
                const SizedBox(width: 8),
                const Text('Admin Console Access', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ],
            ),
            content: const Text(
              'No Admin Password is set on this TV. Would you like to enter the Admin Console?\n\n'
              '(Tip: You can set an Admin Password in Settings to lock this console anytime).',
              style: TextStyle(color: Colors.white70, fontSize: 13.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: _accentColor, foregroundColor: Colors.black),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (mounted) {
                    setState(() {
                      _consoleIsGuestMode = false;
                      _consoleInitialTab = tab;
                      _showDebugConsole = true;
                    });
                  }
                },
                child: const Text('Enter Admin Console', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      );
      return;
    }

    final bool mustPromptPassword = _profileManager.hasAdminPassword &&
        (requirePasswordUnlock || _profileManager.lockConsoleWithPassword);
    if (!mustPromptPassword) {
      setState(() {
        _consoleIsGuestMode = false;
        _consoleInitialTab = tab;
        _showDebugConsole = true;
      });
      return;
    }

    final ctrl = TextEditingController();
    String? errText;
    bool isVerifying = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            Future<void> submitUnlock() async {
              if (isVerifying) return;
              setDlg(() {
                isVerifying = true;
                errText = null;
              });
              final ok = await _profileManager.verifyAdminPassword(ctrl.text);
              if (!ctx.mounted) return;
              if (ok) {
                Navigator.pop(ctx);
                if (mounted) {
                  setState(() {
                    _consoleIsGuestMode = false;
                    _consoleInitialTab = tab;
                    _showDebugConsole = true;
                  });
                }
              } else {
                CastidoLogger.warn('Admin Unlock failed: incorrect password');
                setDlg(() {
                  isVerifying = false;
                  errText = 'Incorrect Password';
                });
              }
            }

            return AlertDialog(
              backgroundColor: const Color(0xFF0B1120),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: _accentColor.withOpacity(0.6)),
              ),
              title: Row(
                children: [
                  Icon(Icons.lock_rounded, color: _accentColor),
                  const SizedBox(width: 8),
                  const Text('Admin Unlock', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    obscureText: true,
                    enabled: !isVerifying,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Enter Admin Password',
                      hintStyle: const TextStyle(color: Colors.white38),
                      errorText: errText,
                      filled: true,
                      fillColor: const Color(0xFF131D33),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                    onSubmitted: (_) => submitUnlock(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isVerifying ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: _accentColor, foregroundColor: Colors.black),
                  onPressed: isVerifying ? null : submitUnlock,
                  child: Text(isVerifying ? 'Checking...' : 'Unlock', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
    ctrl.dispose();
  }

  Widget _buildGuestQrTvOverlay() {
    final cfg = _guestManager.config;
    final remoteUrl = _guestManager.buildGuestRemoteUrl(_devServer.localIp, _devServer.port);
    final wifiQr = _guestManager.buildWifiQrPayload();

    return Container(
      color: Colors.black.withOpacity(0.70),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1120),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _accentColor.withOpacity(0.7), width: 1.8),
            boxShadow: [BoxShadow(color: _accentColor.withOpacity(0.25), blurRadius: 36)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.qr_code_2_rounded, color: _accentColor, size: 24),
                  const SizedBox(width: 10),
                  const Text(
                    'CASTIDO GUEST REMOTE',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (wifiQr.isNotEmpty) ...[
                    Column(
                      children: [
                        const Text('1. JOIN WI-FI', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: QrImageView(data: wifiQr, version: QrVersions.auto, size: 170, backgroundColor: Colors.white, padding: const EdgeInsets.all(10)),
                        ),
                        const SizedBox(height: 6),
                        Text(cfg.wifiSsid, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                      ],
                    ),
                    const SizedBox(width: 24),
                  ],
                  Column(
                    children: [
                      Text(wifiQr.isNotEmpty ? '2. OPEN REMOTE' : 'SCAN TO CONTROL TV', style: TextStyle(color: _accentColor, fontSize: 11, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: QrImageView(data: remoteUrl, version: QrVersions.auto, size: 170, backgroundColor: Colors.white, padding: const EdgeInsets.all(10)),
                      ),
                      const SizedBox(height: 6),
                      Text('Token: ${cfg.guestToken}', style: const TextStyle(color: Colors.white54, fontSize: 11, fontFamily: 'monospace')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.orangeAccent, side: const BorderSide(color: Colors.orangeAccent)),
                    onPressed: () async {
                      await _guestManager.rotateToken();
                      setState(() {});
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Kick & New QR'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _accentColor, foregroundColor: Colors.black),
                    onPressed: () {
                      setState(() => _showGuestQrPopup = false);
                      _focusNode.requestFocus();
                    },
                    child: const Text('Close (Esc / G)', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _revealNavBar() {
    if (!_navBarVisible && mounted) {
      setState(() => _navBarVisible = true);
    }
    _navBarHideTimer?.cancel();
    if (_navBarAutoHideSec > 0) {
      _navBarHideTimer = Timer(Duration(seconds: _navBarAutoHideSec), () {
        if (mounted && !_showRecentWindows && !_showDebugConsole) {
          setState(() => _navBarVisible = false);
        }
      });
    }
  }

  Future<void> _bringCastidoHome() async {
    if (mounted) {
      setState(() {
        _showDebugConsole = false;
        _consoleIsGuestMode = false;
        _showEvalSearchBar = false;
        _showRecentWindows = false;
        _showGuestQrPopup = false;
        _showPairingQrPopup = false;
      });
      _focusNode.requestFocus();
    }
    try {
      await Process.run('bash', [
        '-c',
        'wmctrl -a "Castido 2.0" 2>/dev/null || xdotool search --name "Castido 2.0" windowactivate 2>/dev/null || true'
      ]);
    } catch (_) {}
    _notify("Castido Home");
  }

  Future<void> _handleOsBackAction({bool asGuest = false}) async {
    if (_showRecentWindows) {
      setState(() => _showRecentWindows = false);
      return;
    }
    if (_showGuestQrPopup || _showPairingQrPopup) {
      setState(() {
        _showGuestQrPopup = false;
        _showPairingQrPopup = false;
      });
      _focusNode.requestFocus();
      return;
    }
    if (_showEvalSearchBar) {
      setState(() => _showEvalSearchBar = false);
      _focusNode.requestFocus();
      return;
    }
    if (_showDebugConsole) {
      setState(() {
        _showDebugConsole = false;
        _consoleIsGuestMode = false;
      });
      _focusNode.requestFocus();
      return;
    }
    final winInfo = await CastidoIsolationManager.classifyActiveX11WindowWithId(
      allowedApps: asGuest ? _guestManager.config.allowedApps : null,
    );
    final status = winInfo['status'] ?? 'blocked';
    final winId = winInfo['winId'];
    if (status == 'castido') return;
    if (asGuest && status == 'blocked') {
      _triggerPermissionDenied('Protected Window in Guest Mode');
      return;
    }
    if (winId != null && winId.isNotEmpty) {
      String meta = '';
      try {
        final xp = await Process.run('xprop', ['-id', winId, 'WM_CLASS']);
        if (xp.exitCode == 0) meta += ' ${xp.stdout.toString().toLowerCase()}';
        final nm = await Process.run('xdotool', ['getwindowname', winId]);
        if (nm.exitCode == 0) meta += ' ${nm.stdout.toString().toLowerCase()}';
      } catch (_) {}
      final bool isNavigable = RegExp(r'firefox|chrom|brave|youtube|nemo|thunar|pcmanfm|nautilus|dolphin|files').hasMatch(meta);
      if (isNavigable) {
        await Process.run('xdotool', ['key', '--clearmodifiers', 'alt+Left']);
      } else {
        await Process.run('xdotool', ['key', '--clearmodifiers', 'Escape']);
      }
    } else if (!asGuest) {
      await Process.run('xdotool', ['key', '--clearmodifiers', 'alt+Left']);
    }
  }

  Future<void> _openRecentSwitcher({bool asGuest = false}) async {
    final bool fromGuest = asGuest || _isRecentGuestPointer();
    final List<Map<String, String>> wins = [];
    try {
      final res = await Process.run('bash', [
        '-c',
        'wmctrl -lx 2>/dev/null || wmctrl -l 2>/dev/null'
      ]);
      if (res.exitCode == 0) {
        const Map<String, List<String>> aliasMap = {
          'youtube': ['youtube', 'firefox', 'chrom', 'brave'],
          'browser': ['browser', 'firefox', 'chrom', 'brave'],
          'files': ['files', 'nemo', 'thunar', 'pcmanfm', 'nautilus', 'dolphin'],
          'media': ['media', 'vlc', 'mpv', 'kodi'],
          'terminal': ['terminal', 'gnome-terminal', 'xfce4-terminal', 'xterm', 'konsole', 'alacritty', 'kitty'],
        };
        for (final line in res.stdout.toString().split('\n')) {
          final t = line.trim();
          if (t.isEmpty) continue;
          final mx = RegExp(r'^(0x[0-9a-fA-F]+)\s+\S+\s+(\S+)\s+\S+\s+(.+)$').firstMatch(t);
          final m = mx ?? RegExp(r'^(0x[0-9a-fA-F]+)\s+\S+\s+\S+\s+(.+)$').firstMatch(t);
          final winId = m != null ? m.group(1)! : '';
          final wmClass = mx != null ? mx.group(2)! : '';
          final winTitle = mx != null ? mx.group(3)! : (m != null ? m.group(2)! : t);
          final tl = winTitle.toLowerCase().trim();
          final cl = wmClass.toLowerCase().trim();
          final combined = '$cl $tl';
          if (tl.contains('castidonavpill') || tl.contains('floating_nav_pill') || tl.contains('castido 2.0')) continue;
          if (cl.contains('nemo-desktop') || cl.contains('xfdesktop') || cl.contains('pcmanfm-desktop') || tl == 'desktop') continue;
          if (fromGuest) {
            if (CastidoIsolationManager.isWindowTitleBlockedForGuest(combined)) continue;
            final isAllowed = _guestManager.config.allowedApps.any((a) {
              final al = a.trim().toLowerCase();
              if (combined.contains(al)) return true;
              final list = aliasMap[al];
              return list != null && list.any((tok) => combined.contains(tok));
            });
            if (!isAllowed) continue;
          }
          final snap = _snapshotFileForWinId(winId);
          if (snap != null) {
            try { await FileImage(snap).evict(); } catch (_) {}
          }
          wins.add({'id': winId, 'class': wmClass, 'title': winTitle});
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _recentWindows = wins;
        _recentSelectedIndex = 0;
        _showRecentWindows = !_showRecentWindows;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_recentScrollCtrl.hasClients) _recentScrollCtrl.jumpTo(0);
      });
    }
  }

  void _scrollRecentCardIntoView(int idx) {
    if (!_recentScrollCtrl.hasClients) return;
    final target = (idx * 263.0 - 120.0).clamp(0.0, _recentScrollCtrl.position.maxScrollExtent);
    _recentScrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  String _colorHex(Color c) => '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Future<Map<String, dynamic>> _handleToolBusChannel(String channel, Map<String, dynamic> payload) async {
    switch (channel) {
      case 'input.batch':
        final segs = (payload['segments'] is List) ? payload['segments'] as List : <dynamic>[];
        // Tool Bus automation always passes through the strict Guest Segment Execution Gate
        return await _executeActionBatch(segs, true);

      case 'ui.osd':
        final rawMsg = (payload['message'] ?? '').toString().replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
        final bounded = rawMsg.length > 80 ? rawMsg.substring(0, 80) : rawMsg;
        if (bounded.isNotEmpty) _notify(bounded);
        return {'ok': true};

      case 'state.query':
        final winInfo = await CastidoIsolationManager.classifyActiveX11WindowWithId();
        return {
          'ok': true,
          'mode': _engineMode,
          'themeName': _themeName,
          'activeWindowClass': winInfo['status'] ?? 'unknown',
          'screenWidth': _lastScreenSize.width.round(),
          'screenHeight': _lastScreenSize.height.round(),
        };

      default:
        return {'ok': false, 'error': 'Unknown Tool Bus channel: $channel'};
    }
  }

  Future<Map<String, dynamic>> _executeActionBatch(List<dynamic> segments, bool asGuest) async {
    final int limit = math.min(segments.length, 20);
    int executed = 0;
    final cfg = _guestManager.config;

    for (int i = 0; i < limit; i++) {
      final seg = segments[i];
      if (seg is! Map) {
        return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Invalid segment #$i'};
      }
      final act = (seg['action'] ?? '').toString().toLowerCase().trim();

      if (act == 'nav') {
        if (asGuest && !cfg.allowDpad) {
          _triggerPermissionDenied('Segment #$i blocked: D-Pad disabled');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final dir = (seg['dir'] ?? '').toString().toLowerCase();
        if (dir == 'up' || dir == 'left') {
          _rotate(-1);
        } else if (dir == 'down' || dir == 'right') {
          _rotate(1);
        } else if (dir == 'select' && _apps.isNotEmpty) {
          final cmd = (_apps[_selectedIndex]['cmd'] ?? '').toString();
          if (asGuest && cmd.isNotEmpty && !CastidoIsolationManager.isCommandAllowedForGuest(cmd)) {
            _triggerPermissionDenied('Segment #$i blocked: Restricted App');
            return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
          }
          _launchApp(_apps[_selectedIndex], asGuest: asGuest);
        }
        executed++;
      } else if (act == 'vol' || act == 'vol_up' || act == 'vol_down' || act == 'vol_mute') {
        if (asGuest && !cfg.allowVolume) {
          _triggerPermissionDenied('Segment #$i blocked: Volume disabled');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final op = act == 'vol' ? (seg['op'] ?? 'vol_up').toString().toLowerCase() : act;
        if (const {'vol_up', 'vol_down', 'vol_mute'}.contains(op)) {
          _handleVolumeAction(op);
          executed++;
        } else {
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Invalid volume op at segment #$i'};
        }
      } else if (act == 'home') {
        await _bringCastidoHome();
        executed++;
      } else if (act == 'back') {
        await _handleOsBackAction(asGuest: asGuest);
        executed++;
      } else if (act == 'type') {
        if (asGuest && !cfg.allowKeyboard) {
          _triggerPermissionDenied('Segment #$i blocked: Keyboard disabled');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final text = (seg['text'] ?? '').toString().replaceAll(RegExp(r'[^a-zA-Z0-9 .,\-_@?!]'), '');
        if (_engineMode == 'eval' && mounted) {
          setState(() => _evalSearchQuery = text);
        } else if (text.isNotEmpty) {
          final safe = await CastidoIsolationManager.isActiveX11WindowSafeForGuestInput();
          if (!safe && asGuest) {
            _triggerPermissionDenied('Segment #$i blocked: Protected Window Typing');
            return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
          }
          if (safe || !asGuest) {
            await Process.run('xdotool', ['type', '--clearmodifiers', '--', text]);
          }
        }
        executed++;
      } else if (act == 'launch_app') {
        final targetName = (seg['name'] ?? '').toString().toLowerCase().trim();
        final match = _apps.cast<Map<String, dynamic>?>().firstWhere(
              (a) => (a?['name'] ?? '').toString().toLowerCase() == targetName,
              orElse: () => null,
            );
        if (match == null) {
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'App not found at segment #$i'};
        }
        final cmd = (match['cmd'] ?? '').toString();
        if (asGuest && cmd.isNotEmpty && !CastidoIsolationManager.isCommandAllowedForGuest(cmd)) {
          _triggerPermissionDenied('Segment #$i blocked: Restricted App "$targetName"');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        _launchApp(match, asGuest: asGuest);
        executed++;
      } else if (act == 'delay' || act == 'wait') {
        final ms = ((seg['ms'] as num?)?.toInt() ?? 500).clamp(0, 10000);
        await Future.delayed(Duration(milliseconds: ms));
        executed++;
      } else if (act == 'osd' || act == 'notify') {
        final msg = (seg['message'] ?? seg['text'] ?? '').toString().replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
        if (msg.isNotEmpty) {
          _notify(msg.length > 80 ? msg.substring(0, 80) : msg);
        }
        executed++;
      } else if (act == 'set_pref') {
        final key = (seg['key'] ?? '').toString().trim();
        if (key.isEmpty || key.startsWith('_sys_') || !RegExp(r'^[a-zA-Z0-9_.-]{1,48}$').hasMatch(key)) {
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Invalid pref key at segment #$i'};
        }
        final val = seg['value'];
        if (mounted) {
          setState(() => _userPrefs[key] = val);
        } else {
          _userPrefs[key] = val;
        }
        await CastidoThemeVault.saveUserPrefs(_activeThemeId, _userPrefs);
        executed++;
      } else if (act == 'key') {
        if (asGuest && !cfg.allowKeyboard) {
          _triggerPermissionDenied('Segment #$i blocked: Keyboard disabled for guests');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final keyName = (seg['key'] ?? '').toString().trim();
        const guestSafeKeys = {
          'Return', 'Escape', 'space', 'Left', 'Right', 'Up', 'Down',
          'Tab', 'BackSpace', 'Home', 'End', 'Prior', 'Next',
        };
        if (asGuest && !guestSafeKeys.contains(keyName)) {
          _triggerPermissionDenied('Segment #$i blocked: Key "$keyName" restricted for guests');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        if (!RegExp(r'^[a-zA-Z0-9_+-]{1,32}$').hasMatch(keyName)) {
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Invalid key at segment #$i'};
        }
        final winInfo = await CastidoIsolationManager.classifyActiveX11WindowWithId();
        if (asGuest && (winInfo['status'] == 'blocked' || winInfo['status'] != 'media')) {
          _triggerPermissionDenied('Segment #$i blocked: Key Restricted Outside Media Window');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        if (winInfo['winId'] != null && asGuest) {
          await Process.run('xdotool', ['key', '--window', winInfo['winId']!, keyName]);
        } else {
          await Process.run('xdotool', ['key', '--clearmodifiers', keyName]);
        }
        executed++;
      } else if (act == 'open_url' || act == 'open_media') {
        final rawApp = (seg['app'] ?? (act == 'open_media' ? 'mpv' : 'chromium')).toString().toLowerCase().trim();
        const allowedApps = {'mpv', 'vlc', 'chromium', 'chromium-browser', 'google-chrome', 'brave-browser', 'firefox'};
        if (!allowedApps.contains(rawApp)) {
          _triggerPermissionDenied('Segment #$i blocked: App "$rawApp" not allowed');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final rawTarget = (seg['url'] ?? seg['source'] ?? '').toString().trim();
        if (rawTarget.isEmpty) {
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Missing url/source at segment #$i'};
        }
        String resolvedTarget = '';
        if (RegExp(r'^https?://[a-zA-Z0-9\-._~:/?#\[\]@!$&()*+,;=%]+$').hasMatch(rawTarget)) {
          resolvedTarget = rawTarget;
        } else if (act == 'open_media' && !rawTarget.contains('..') && !rawTarget.contains("'") && !rawTarget.contains('"')) {
          resolvedTarget = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, rawTarget);
        } else {
          _triggerPermissionDenied('Segment #$i blocked: Unsafe URL/source');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final int? w = (seg['width'] as num?)?.round().clamp(160, 3840);
        final int? h = (seg['height'] as num?)?.round().clamp(120, 2160);
        final bool fs = seg['fullscreen'] == true;
        final bool kiosk = seg['kiosk'] == true;

        String cmdStr;
        if (rawApp == 'mpv') {
          final geom = (w != null && h != null) ? '--geometry=${w}x${h} ' : '';
          final fsFlag = fs ? '--fs ' : '';
          cmdStr = 'mpv $fsFlag$geom"$resolvedTarget"';
        } else if (rawApp == 'vlc') {
          final fsFlag = fs ? '--fullscreen ' : '';
          cmdStr = 'vlc $fsFlag"$resolvedTarget"';
        } else {
          final kioskFlag = (kiosk || fs) ? '--kiosk ' : '';
          cmdStr = '$rawApp $kioskFlag"$resolvedTarget"';
          if (w != null && h != null && !kiosk && !fs && rawApp != 'firefox') {
            cmdStr = '$rawApp --app="$resolvedTarget" --window-size=$w,$h';
          }
        }
        _safeRunShell(cmdStr, pauseMedia: true, asGuest: asGuest);
        executed++;
      } else if (act == 'click' || act == 'tap') {
        if (asGuest && !cfg.allowTouchpad) {
          _triggerPermissionDenied('Segment #$i blocked: Touchpad disabled for guests');
          return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
        }
        final rx = (seg['rx'] as num?)?.toDouble();
        final ry = (seg['ry'] as num?)?.toDouble();
        final btn = ((seg['button'] as num?)?.toInt() ?? 1) == 3 ? 3 : 1;
        final dbl = seg['double'] == true;
        final target = (seg['target'] ?? 'active').toString().toLowerCase();

        final winInfo = await CastidoIsolationManager.classifyActiveX11WindowWithId();
        final winClass = winInfo['status'] ?? 'blocked';
        final targetWinId = winInfo['winId'];

        // Strict window isolation applies to GUESTS only — ADMIN is never artificially blocked!
        if (asGuest) {
          if (winClass == 'blocked' || (target == 'media' && winClass != 'media')) {
            _triggerPermissionDenied('Segment #$i blocked: Protected Window Click');
            return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
          }
          if (rx != null && ry != null && (winClass != 'media' || targetWinId == null)) {
            _triggerPermissionDenied('Segment #$i blocked: Coordinate Click Locked Outside Safe Media Window');
            return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Permission Denied at segment #$i'};
          }
        }

        if (rx != null && ry != null) {
          final clRx = rx.clamp(0.0, 1.0);
          final clRy = ry.clamp(0.0, 1.0);
          final absX = (clRx * _lastScreenSize.width).round();
          final absY = (clRy * _lastScreenSize.height).round();
          if (asGuest && targetWinId != null) {
            await Process.run('xdotool', [
              'mousemove', '--sync', '$absX', '$absY',
              'click', '--window', targetWinId,
              if (dbl) ...['--repeat', '2'],
              '$btn',
            ]);
          } else {
            // Admin click (supports desktop / active window / any coordinate directly)
            await Process.run('xdotool', [
              'mousemove', '--sync', '$absX', '$absY',
              'click',
              if (dbl) ...['--repeat', '2'],
              '$btn',
            ]);
          }
        } else {
          if (winClass == 'media' && targetWinId != null) {
            await Process.run('xdotool', ['click', '--window', targetWinId, if (dbl) ...['--repeat', '2'], '$btn']);
          } else {
            if (asGuest && winClass == 'castido') _lastGuestPointerAt = DateTime.now();
            await Process.run('xdotool', ['click', if (dbl) ...['--repeat', '2'], '$btn']);
          }
        }
        executed++;
      } else if (!asGuest && const {'debug', 'reload', 'reboot', 'power_off', 'cmd'}.contains(act)) {
        if (act == 'cmd') {
          final cmd = (seg['command'] ?? '').toString();
          if (!CastidoSecurityGuard.isShellCommandSafe(cmd)) {
            _triggerPermissionDenied('Segment #$i blocked by SecurityGuard (Destructive Cmd)');
            return {'ok': false, 'executedCount': executed, 'blockedAtSegment': i, 'error': 'Blocked by SecurityGuard at segment #$i'};
          }
          _safeRunShell(cmd);
        } else {
          _handleOverlayAction({'action': act});
        }
        executed++;
      } else {
        _triggerPermissionDenied('Segment #$i blocked: "$act" is restricted!');
        return {
          'ok': false,
          'executedCount': executed,
          'blockedAtSegment': i,
          'error': 'Permission Denied at segment #$i ($act)',
        };
      }
    }
    return {'ok': true, 'executedCount': executed};
  }

  bool _isRecentGuestPointer() {
    return DateTime.now().difference(_lastGuestPointerAt).inMilliseconds < 1200;
  }

  void _triggerPermissionDenied(String reason) {
    CastidoLogger.warn('PERMISSION DENIED: $reason');
    if (!mounted) return;
    setState(() => _permissionDeniedMsg = reason);
    _permissionDeniedTimer?.cancel();
    _permissionDeniedTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _permissionDeniedMsg = null);
    });
  }

  Future<bool> _handleGuestMouseInput(Map<String, dynamic> data) async {
    final kind = (data['kind'] ?? '').toString().toLowerCase();
    if (kind != 'move') {
      _lastGuestPointerAt = DateTime.now();
    }
    if ((_showGuestQrPopup && !_guestQrReadOnly) || _showPairingQrPopup) {
      if (kind == 'click') {
        _triggerPermissionDenied('Protected Pairing QR Overlay');
      }
      return false;
    }

    if (kind == 'move') {
      final dx = ((data['dx'] as num?)?.round() ?? 0).clamp(-600, 600);
      final dy = ((data['dy'] as num?)?.round() ?? 0).clamp(-600, 600);
      _fastPointer.moveRelative(dx, dy);
      return true;
    }

    // Check BOTH focused active window AND the exact X11 window under the cursor!
    final winInfo = await CastidoIsolationManager.classifyPointerTargetX11Window(allowedApps: _guestManager.config.allowedApps);
    final winClass = winInfo['status'] ?? 'blocked';
    final targetWinId = winInfo['winId'];

    if (winClass == 'blocked') {
      if (kind == 'click') {
        _triggerPermissionDenied('Protected Admin Window / Terminal / Console');
      }
      return false;
    }

    if (kind == 'scroll') {
      final btn = (data['dir'] ?? 'down').toString().toLowerCase() == 'up' ? '4' : '5';
      await Process.run('xdotool', ['click', '--clearmodifiers', '--repeat', '6', btn]);
      return true;
    } else if (kind == 'click') {
      final btn = ((data['button'] as num?)?.toInt() ?? 1) == 3 ? 3 : 1;
      final dbl = data['double'] == true;
      if (winClass == 'castido') {
        _lastGuestPointerAt = DateTime.now();
        if (btn == 3) {
          _triggerPermissionDenied('Desktop Context Menu Locked on Castido Shell');
          return false;
        }
        await Process.run('xdotool', ['click', if (dbl) ...['--repeat', '2'], '$btn']);
      } else if (winClass == 'media') {
        // Hardware-level XTest click directly under cursor for full GTK/Qt file & tab interaction
        await Process.run('xdotool', ['click', if (dbl) ...['--repeat', '2'], '$btn']);
      } else {
        await Process.run('xdotool', ['click', if (dbl) ...['--repeat', '2'], '$btn']);
      }
      return true;
    }
    return false;
  }

  Widget _buildPermissionDeniedOsd() {
    return Positioned(
      top: 32,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xF025070B),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.redAccent, width: 1.6),
              boxShadow: [
                BoxShadow(color: Colors.redAccent.withOpacity(0.35), blurRadius: 24),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.gpp_bad_rounded, color: Colors.redAccent, size: 24),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'PERMISSION DENIED!',
                      style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1.2),
                    ),
                    Text(
                      _permissionDeniedMsg ?? 'Action blocked by Castido Isolation Guard',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _updateWifiSignal() {
    int next = -1;
    try {
      final wf = File('/proc/net/wireless');
      if (wf.existsSync()) {
        final lines = wf.readAsLinesSync();
        for (final line in lines.skip(2)) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final parts = trimmed.split(RegExp(r'\s+'));
          if (parts.length >= 3) {
            final rawLink = parts[2].replaceAll('.', '');
            final link = double.tryParse(rawLink);
            if (link != null && link > 0) {
              next = ((link / 70.0) * 100.0).round().clamp(1, 100);
              break;
            }
          }
        }
      }
      if (next < 0) {
        final netDir = Directory('/sys/class/net');
        if (netDir.existsSync()) {
          for (final ent in netDir.listSync()) {
            final name = ent.uri.pathSegments.where((s) => s.isNotEmpty).last;
            if (name == 'lo' || name.startsWith('wl') || name.startsWith('docker') || name.startsWith('veth')) continue;
            final st = File('${ent.path}/operstate');
            if (st.existsSync() && st.readAsStringSync().trim() == 'up') {
              next = 101; // Ethernet / LAN connected
              break;
            }
          }
        }
      }
    } catch (_) {}
    if (next != _wifiSignal && mounted) {
      setState(() => _wifiSignal = next);
    }
  }

  Widget _buildEvalSearchOverlay() {
    final double topOffset = (_navBarEnabled && _navBarAnchor.startsWith('top')) ? 86.0 : 22.0;
    return Positioned(
      top: topOffset,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          width: 440,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xE808142C),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: _accentColor.withOpacity(0.85), width: 1.5),
            boxShadow: [
              BoxShadow(color: _accentColor.withOpacity(0.25), blurRadius: 22),
              BoxShadow(color: Colors.black.withOpacity(0.55), blurRadius: 16),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: _accentColor, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _evalSearchCtrl,
                  focusNode: _evalSearchFocus,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
                  cursorColor: _accentColor,
                  decoration: const InputDecoration(
                    hintText: 'Search apps...',
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 14.5),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  onChanged: (val) => setState(() {
                    _evalSearchQuery = val;
                    _evalSelectedIndex = 0;
                  }),
                  onSubmitted: (_) {
                    setState(() => _showEvalSearchBar = false);
                    _focusNode.requestFocus();
                  },
                ),
              ),
              if (_evalSearchQuery.isNotEmpty)
                IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _evalSearchCtrl.clear();
                    setState(() {
                      _evalSearchQuery = '';
                      _evalSelectedIndex = 0;
                    });
                  },
                  icon: const Icon(Icons.backspace_outlined, color: Colors.white60, size: 18),
                ),
              IconButton(
                tooltip: 'Close Search',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() => _showEvalSearchBar = false);
                  _focusNode.requestFocus();
                },
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeOsd() {
    final double barFrac = (_volumeOsdPercent / 120.0).clamp(0.0, 1.0);
    return Positioned(
      top: 28,
      right: 36,
      child: IgnorePointer(
        child: Container(
          width: 220,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xDD080F1E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _accentColor.withOpacity(0.55), width: 1.2),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 16),
            ],
          ),
          child: Row(
            children: [
              Icon(
                _volumeOsdMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                color: _volumeOsdMuted ? Colors.redAccent : _accentColor,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _volumeOsdMuted ? 0.0 : barFrac,
                    minHeight: 6,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _volumeOsdMuted ? Colors.redAccent : _accentColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _volumeOsdMuted ? 'MUTE' : '$_volumeOsdPercent%',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _notify(String msg) {
    CastidoLogger.info(msg);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF0F172A),
          content: Text(msg, style: TextStyle(color: _accentColor, fontWeight: FontWeight.bold)),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }

  bool _isCommandInstalled(String cmd) {
    if (cmd.trim().isEmpty) return false;
    final parts = cmd.split(RegExp(r'\|\||&&|;'));
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final bin = trimmed.split(RegExp(r'\s+')).first.replaceAll('"', '').replaceAll("'", '');
      final cleanBin = bin.split('/').last;
      if (cleanBin.isNotEmpty) {
        try {
          final res = Process.runSync('which', [cleanBin]);
          if (res.exitCode == 0 && res.stdout.toString().trim().isNotEmpty) return true;
        } catch (_) {}
      }
    }
    return false;
  }

  Future<void> _resolveMethod2CategoryApps() async {
    bool changed = false;
    for (final app in _apps) {
      final String cat = (app['category'] ?? '').toString().trim();
      if (cat.isEmpty) continue;
      final String cmd = (app['cmd'] ?? '').toString().trim();
      final bool alreadyInstalled = cmd.isNotEmpty &&
          (cmd.startsWith('http') || cmd.startsWith('__OPEN_') || _isCommandInstalled(cmd));
      if (alreadyInstalled) {
        if (app['installed'] != true) {
          app['installed'] = true;
          changed = true;
        }
        continue;
      }
      final found = await CastidoAppsManager.findFirstInstalledByCategory(cat);
      if (!mounted) return;
      if (found != null && found.execCmd.trim().isNotEmpty) {
        app['resolvedCmd'] = found.execCmd;
        app['resolvedAppName'] = found.name;
        app['installed'] = true;
        if (app['replaceName'] != false) {
          app['name'] = found.name;
        }
        final bool allowReplace = (app['replaceIcon'] != false);
        final String foundIcon = (found.resolvedIconPath ?? '').trim();
        if (allowReplace && foundIcon.isNotEmpty && File(foundIcon).existsSync()) {
          app['iconPath'] = foundIcon;
        } else {
          app['iconPath'] = (app['designerIconPath'] ?? app['iconPath'] ?? '').toString();
        }
        changed = true;
      } else if (app['installed'] != false) {
        app['installed'] = false;
        changed = true;
      }
    }
    if (changed && mounted) {
      _styledIconCache.clear();
      PaintingBinding.instance.imageCache.clear();
      setState(() {});
    }
  }

  Future<void> _launchApp(Map<String, dynamic> app, {bool asGuest = false}) async {
    final cmd = (app['cmd'] ?? '').toString().trim();
    final resolvedCmd = (app['resolvedCmd'] ?? '').toString().trim();
    final String rawCat = (app['category'] ?? '').toString().trim();
    final String pkg = (app['package'] ?? '').toString().trim();
    final bool fromGuest = asGuest || _isRecentGuestPointer();
    if (fromGuest && cmd != '__OPEN_APPS__' && cmd != '__OPEN_SETTINGS__') {
      final appName = (app['name'] ?? '').toString();
      final origName = (app['originalName'] ?? appName).toString();
      if (!_guestManager.isAppAllowed(appName) && !_guestManager.isAppAllowed(origName)) {
        _triggerPermissionDenied('App Not Permitted in Guest Mode: $appName');
        return;
      }
    }
    if (cmd == '__OPEN_APPS__') {
      _requestOpenConsole(tab: 'apps', asGuest: fromGuest);
      return;
    }
    if (cmd == '__OPEN_SETTINGS__') {
      _requestOpenConsole(tab: 'settings', asGuest: fromGuest);
      return;
    }

    String launchCmd = '';
    if (cmd.isNotEmpty && (cmd.startsWith('http') || _isCommandInstalled(cmd))) {
      launchCmd = cmd;
    } else if (resolvedCmd.isNotEmpty && _isCommandInstalled(resolvedCmd)) {
      launchCmd = resolvedCmd;
    } else if (cmd.isNotEmpty) {
      launchCmd = cmd;
    } else if (rawCat.isEmpty && pkg.isNotEmpty) {
      launchCmd = pkg;
    }

    if (launchCmd.isNotEmpty && (launchCmd.startsWith('http') || _isCommandInstalled(launchCmd))) {
      final label = (app['resolvedAppName'] ?? app['name'] ?? 'App').toString();
      CastidoAppsManager.recordAppUsage(appName: label, execCmd: launchCmd);
      _safeRunShell(launchCmd, pauseMedia: true, asGuest: fromGuest);
      _notify("Launching $label...");
      return;
    }

    if (rawCat.isNotEmpty) {
      final found = await CastidoAppsManager.findFirstInstalledByCategory(rawCat);
      if (!mounted) return;
      if (found != null && found.execCmd.trim().isNotEmpty) {
        app['resolvedCmd'] = found.execCmd;
        app['resolvedAppName'] = found.name;
        app['installed'] = true;
        final bool allowReplace = (app['replaceIcon'] != false);
        final String foundIcon = (found.resolvedIconPath ?? '').trim();
        if (allowReplace && foundIcon.isNotEmpty && File(foundIcon).existsSync()) {
          app['iconPath'] = foundIcon;
        }
        setState(() {});
        CastidoAppsManager.recordAppUsage(appName: found.name, execCmd: found.execCmd);
        _safeRunShell(found.execCmd, pauseMedia: true, asGuest: fromGuest);
        _notify("Launching ${found.name}...");
        return;
      }
      if (fromGuest) {
        _triggerPermissionDenied("${app['name']} is not installed (Ask TV Owner to install)");
        return;
      }
      final String? safePkg = (pkg.isNotEmpty ? CastidoAppsManager.sanitizePackageName(pkg) : null) ??
          CastidoAppsManager.defaultPackageForCategory(rawCat);
      if (safePkg != null) {
        CastidoAppsManager.pendingAptPrefill = safePkg;
        CastidoAppsManager.pendingAptAppName = (app['name'] ?? safePkg).toString();
        CastidoAppsManager.pendingAptIconPath = (app['iconPath'] ?? '').toString();
        CastidoAppsManager.pendingAptMessage = 'No app installed for category "$rawCat". Install $safePkg?';
        _notify("No $rawCat app installed. Opening App Installer ($safePkg)...");
      } else {
        CastidoAppsManager.clearPendingPrefill();
        _notify("No app installed for category \"$rawCat\". Install one from Apps tab.");
      }
      _requestOpenConsole(tab: 'apps', asGuest: false);
      return;
    }

    if (fromGuest) {
      _triggerPermissionDenied("${app['name']} is not installed (Ask TV Owner to install)");
      return;
    }

    final String appType = (app['type'] ?? 'apt').toString().toLowerCase();
    final String rawCandidate = appType == 'webapp'
        ? (pkg.isNotEmpty ? pkg : 'chromium')
        : (pkg.isNotEmpty ? pkg : (app['name'] ?? '').toString().split(' ').first);
    final String? safePkg = CastidoAppsManager.sanitizePackageName(rawCandidate);
    if (safePkg != null) {
      CastidoAppsManager.pendingAptPrefill = safePkg;
      CastidoAppsManager.pendingAptAppName = (app['name'] ?? safePkg).toString();
      CastidoAppsManager.pendingAptIconPath = (app['iconPath'] ?? '').toString();
      CastidoAppsManager.pendingAptMessage = appType == 'webapp'
          ? "${app['name']} needs a browser ($safePkg)."
          : "${app['name']} ($safePkg) is not installed yet.";
      CastidoLogger.warn('App not installed: ${app['name']}, pre-filling apt with: $safePkg');
      _notify(appType == 'webapp'
          ? "${app['name']} needs a browser ($safePkg). Opening App Installer..."
          : "${app['name']} is not installed. Opening App Installer...");
    } else {
      CastidoAppsManager.clearPendingPrefill();
      CastidoLogger.warn('Invalid package name rejected for ${app['name']}: $rawCandidate');
      _notify("${app['name']} is not installed. Enter package name in Apps tab.");
    }
    _requestOpenConsole(tab: 'apps', asGuest: false);
  }

  double _evalMathExpr(String expr, Map<String, double> vars) {
    try {
      return _MathExprParser(expr, vars).parse();
    } catch (_) {
      return 0.0;
    }
  }

  Offset _computeItemPosition(int index, Size size) {
    final origin = Offset(size.width * _originX, size.height * _originY);
    final int dist = index - _selectedIndex;

    switch (_mathCurve) {
      case 'custom':
        final vars = <String, double>{
          'dist': dist.toDouble(),
          'index': index.toDouble(),
          'count': _apps.length.toDouble(),
          'spacing': _spacing,
          'pi': math.pi,
        };
        final dx = _formulaX.isNotEmpty ? _evalMathExpr(_formulaX, vars) : dist * _spacing;
        final dy = _formulaY.isNotEmpty ? _evalMathExpr(_formulaY, vars) : 0.0;
        return Offset(origin.dx + dx, origin.dy + dy);
      case 'vertical':
        return Offset(origin.dx, origin.dy + (dist * _spacing));
      case 'circle':
        final angleStep = (2 * math.pi) / _apps.length;
        final currentAngle = dist * angleStep - (math.pi / 2);
        return Offset(
          origin.dx + _spacing * math.cos(currentAngle),
          origin.dy + _spacing * math.sin(currentAngle),
        );
      case 'arc':
        return Offset(
          origin.dx + (dist * _spacing),
          origin.dy + (math.pow(dist.abs(), 1.6) * 18.0),
        );
      case 'horizontal':
      default:
        return Offset(origin.dx + (dist * _spacing), origin.dy);
    }
  }

  Widget _buildGenericOverlay(Map<String, dynamic> overlay, Size size) {
    final String? showIfPref = overlay['showIfPref']?.toString();
    if (showIfPref != null && showIfPref.isNotEmpty && _userPrefs[showIfPref] != true) {
      return const SizedBox.shrink();
    }
    final String? showIfNotPref = overlay['showIfNotPref']?.toString();
    if (showIfNotPref != null && showIfNotPref.isNotEmpty && _userPrefs[showIfNotPref] == true) {
      return const SizedBox.shrink();
    }
    final String type = overlay['type'] ?? 'text';
    final pos = overlay['position'] ?? {'x': '50%', 'y': '50%'};
    final double posX = _parseCoordinate(pos['x'], size.width);
    final double posY = _parseCoordinate(pos['y'], size.height);
    final String anchor = pos['anchor'] ?? 'center';
    final bool hasAction = overlay['action'] != null || overlay['command'] != null || overlay['cmd'] != null;

    Widget childWidget;

    switch (type) {
      case 'icon':
      case 'icon_button':
        final IconData icon = _getIconData(overlay['icon'] ?? 'search');
        final double iconSize = (overlay['size'] as num?)?.toDouble() ??
            (overlay['fontSize'] as num?)?.toDouble() ?? 26.0;
        final Color iconColor = _parseColor(overlay['color'], fallback: Colors.white);
        final Color? bgColor = overlay['bg'] != null ? _parseColor(overlay['bg']) : null;
        final double radius = (overlay['radius'] as num?)?.toDouble() ?? 10.0;

        childWidget = Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(radius),
            border: hasAction ? Border.all(color: iconColor.withOpacity(0.5), width: 1.5) : null,
          ),
          child: Icon(icon, size: iconSize, color: iconColor),
        );
        break;

      case 'divider':
      case 'line':
        final double w = _parseCoordinate(overlay['width'] ?? '120', size.width);
        final double h = (overlay['height'] as num?)?.toDouble() ?? 3.0;
        final Color col = _parseColor(overlay['color'], fallback: Colors.white70);
        childWidget = Container(width: w, height: h, color: col);
        break;

      case 'video':
      case 'video_player':
        final String rawSrc = (overlay['source'] ?? overlay['video'] ?? overlay['url'] ?? '').toString();
        final String resolvedSrc = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, rawSrc);
        final double vw = _parseCoordinate(overlay['width'] ?? '320', size.width);
        final double vh = _parseCoordinate(overlay['height'] ?? '200', size.height);
        final double vop = ((overlay['opacity'] as num?)?.toDouble() ?? 0.90).clamp(0.0, 1.0);
        final String vShape = (overlay['shape'] ?? 'rounded').toString();
        final double vRad = (overlay['radius'] as num?)?.toDouble() ?? 16.0;
        final int vSides = (overlay['sides'] as num?)?.toInt() ?? 6;
        final int vStarPts = (overlay['pointsCount'] as num?)?.toInt() ?? 5;
        final double vInnerRatio = (overlay['innerRatio'] as num?)?.toDouble() ?? 0.45;
        final bool vMuted = overlay['muted'] ?? true;
        final bool vLoop = overlay['loop'] ?? true;
        final double vVol = (overlay['volume'] as num?)?.toDouble() ?? 1.0;
        final String vFitStr = (overlay['fit'] ?? 'cover').toString();
        final BoxFit vFit = vFitStr == 'contain'
            ? BoxFit.contain
            : (vFitStr == 'fill' ? BoxFit.fill : BoxFit.cover);
        final Color? vBorderCol = overlay['borderColor'] != null
            ? _parseColor(overlay['borderColor'])
            : null;
        final double vBorderW = (overlay['borderWidth'] as num?)?.toDouble() ?? 0.0;
        final bool vHwAccel = overlay['hwAccel'] ?? false;

        List<Offset>? customPts;
        if (overlay['points'] is List) {
          customPts = (overlay['points'] as List)
              .whereType<List>()
              .where((p) => p.length >= 2)
              .map((p) => Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()))
              .toList();
        }

        childWidget = SizedBox(
          width: vw,
          height: vh,
          child: rawSrc.isEmpty
              ? const SizedBox.shrink()
              : CastidoVideoSurface(
                  key: ValueKey('ov_vid_${resolvedSrc}_${vShape}_${vMuted}_$vLoop'),
                  source: resolvedSrc,
                  muted: vMuted || _themeAudioMuted,
                  paused: _themeVideoPaused,
                  loop: vLoop,
                  volume: vVol,
                  opacity: vop,
                  fit: vFit,
                  shape: vShape,
                  radius: vRad,
                  sides: vSides,
                  starPoints: vStarPts,
                  innerRatio: vInnerRatio,
                  customPoints: customPts,
                  borderColor: vBorderCol,
                  borderWidth: vBorderW,
                  hwAccel: vHwAccel,
                ),
        );
        break;

      case 'image':
        final String src = (overlay['source'] ?? overlay['image'] ?? overlay['url'] ?? '').toString();
        final double w = _parseCoordinate(overlay['width'] ?? '260', size.width);
        final double h = _parseCoordinate(overlay['height'] ?? '150', size.height);
        final double op = ((overlay['opacity'] as num?)?.toDouble() ?? 0.90).clamp(0.0, 1.0);
        final double rad = (overlay['radius'] as num?)?.toDouble() ?? 16.0;
        final String fitStr = (overlay['fit'] ?? 'cover').toString();
        final BoxFit imgFit = fitStr == 'contain'
            ? BoxFit.contain
            : (fitStr == 'fill' ? BoxFit.fill : BoxFit.cover);

        Widget img;
        if (src.startsWith('http')) {
          img = Image.network(src, width: w, height: h, fit: imgFit, errorBuilder: (_, __, ___) => const SizedBox.shrink());
        } else {
          final resolved = CastidoThemeVault.resolveThemeAsset(_activeThemeBaseDir, src);
          img = File(resolved).existsSync()
              ? Image.file(File(resolved), width: w, height: h, fit: imgFit, errorBuilder: (_, __, ___) => const SizedBox.shrink())
              : SizedBox(width: w, height: h);
        }
        childWidget = Opacity(
          opacity: op,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(rad),
            child: img,
          ),
        );
        break;

      case 'clock':
        childWidget = Text(
          _timeString,
          style: TextStyle(
            fontSize: (overlay['fontSize'] as num?)?.toDouble() ?? 32.0,
            fontWeight: FontWeight.w800,
            color: _parseColor(overlay['color'], fallback: Colors.white),
            letterSpacing: 1.5,
          ),
        );
        break;

      case 'text':
      default:
        final String txt = overlay['text'] ?? '';
        final double fSize = (overlay['fontSize'] as num?)?.toDouble() ?? 24.0;
        final bool bold = overlay['bold'] ?? false;
        final bool underline = overlay['underline'] ?? false;
        final double spacing = (overlay['letterSpacing'] as num?)?.toDouble() ?? (bold ? 2.5 : 1.2);
        final Color textColor = _parseColor(overlay['color'], fallback: Colors.white);

        childWidget = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              txt,
              style: TextStyle(
                fontSize: fSize,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                color: textColor,
                letterSpacing: spacing,
              ),
            ),
            if (underline) ...[
              const SizedBox(height: 4),
              Container(width: fSize * 2.8, height: 3.5, color: textColor.withOpacity(0.8)),
            ],
          ],
        );
        break;
    }

    final Offset shift = anchor == 'left'
        ? Offset.zero
        : (anchor == 'right' ? const Offset(-1.0, 0.0) : const Offset(-0.5, -0.5));

    return Positioned(
      left: posX,
      top: posY,
      child: FractionalTranslation(
        translation: shift,
        child: MouseRegion(
          cursor: hasAction ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: hasAction ? () {
              final fromGuest = _isRecentGuestPointer();
              final act = overlay['action']?.toString().toLowerCase() ?? '';
              final cmdStr = (overlay['command'] ?? overlay['cmd'] ?? '').toString();
              if (act == 'batch') {
                _handleOverlayAction({'action': 'batch', 'segments': overlay['segments'] ?? overlay['command'] ?? overlay['cmd']}, asGuest: fromGuest);
                return;
              }
              if (fromGuest) {
                if (const {'debug', 'reload', 'reboot', 'power_off'}.contains(act) ||
                    (cmdStr.isNotEmpty && !CastidoIsolationManager.isCommandAllowedForGuest(cmdStr))) {
                  _triggerPermissionDenied('Restricted Admin Control in Guest Mode');
                  return;
                }
                if (act == 'select' || act == 'enter' || act == 'launch') {
                  if (_apps.isNotEmpty) _launchApp(_apps[_selectedIndex], asGuest: true);
                  return;
                }
                if (act == 'launch_cmd' && cmdStr.isNotEmpty) {
                  _safeRunShell(cmdStr, pauseMedia: true, asGuest: true);
                  return;
                }
              }
              _handleOverlayAction(overlay);
            } : null,
            child: childWidget,
          ),
        ),
      ),
    );
  }

  final Map<String, List<int>> _styledIconCache = {};

  Future<List<int>?> _getStyledAppIconBytes(String? name, int? index, double opacity, String tintHex) async {
    String? iconPath;
    if (index != null && index >= 0 && index < _apps.length) {
      final p = (_apps[index]['iconPath'] ?? '').toString().trim();
      if (p.isNotEmpty) iconPath = p;
    }
    if ((iconPath == null || iconPath.isEmpty) && name != null && name.isNotEmpty) {
      final lower = name.toLowerCase();
      for (final a in _apps) {
        if ((a['name'] ?? '').toString().toLowerCase() == lower) {
          final p = (a['iconPath'] ?? '').toString().trim();
          if (p.isNotEmpty) {
            iconPath = p;
            break;
          }
        }
      }
    }
    if ((iconPath == null || iconPath.isEmpty) && name != null && name.isNotEmpty) {
      final cleanSys = name.trim().toLowerCase();
      if (RegExp(r'^wifi_(off|1|2|3|lan)$').hasMatch(cleanSys)) {
        final sysPath = _resolveBundledAssetPath('assets/icons/$cleanSys.png');
        if (sysPath.isNotEmpty) iconPath = sysPath;
      }
    }
    if (iconPath == null || iconPath.isEmpty) return null;
    final lowerP = iconPath.toLowerCase();
    final okExt = lowerP.endsWith('.png') ||
        lowerP.endsWith('.jpg') ||
        lowerP.endsWith('.jpeg') ||
        lowerP.endsWith('.webp');
    if (!okExt) return null;
    final f = File(iconPath);
    if (!await f.exists() || await f.length() == 0) return null;

    final clampedOp = opacity.clamp(0.05, 1.0);
    final cleanTint = tintHex.replaceAll('#', '').trim().toUpperCase();
    final bool hasTint = RegExp(r'^[0-9A-F]{6}$').hasMatch(cleanTint);
    if (clampedOp >= 0.99 && !hasTint) {
      return await f.readAsBytes();
    }

    final cacheKey = '$iconPath|${(clampedOp * 100).round()}|$cleanTint';
    final cached = _styledIconCache[cacheKey];
    if (cached != null) return cached;

    try {
      final rawBytes = await f.readAsBytes();
      final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: 160);
      final frame = await codec.getNextFrame();
      final srcImg = frame.image;
      final int w = srcImg.width;
      final int h = srcImg.height;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final bounds = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      canvas.saveLayer(bounds, Paint()..color = Color.fromRGBO(255, 255, 255, clampedOp));
      final drawPaint = Paint()..filterQuality = FilterQuality.high;
      if (hasTint) {
        drawPaint.colorFilter = ColorFilter.mode(Color(int.parse('0xFF$cleanTint')), BlendMode.srcIn);
      }
      canvas.drawImage(srcImg, Offset.zero, drawPaint);
      canvas.restore();

      final pic = recorder.endRecording();
      final outImg = await pic.toImage(w, h);
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      srcImg.dispose();
      outImg.dispose();
      pic.dispose();
      if (byteData == null) return rawBytes;
      final outBytes = byteData.buffer.asUint8List();
      if (_styledIconCache.length > 150) _styledIconCache.clear();
      _styledIconCache[cacheKey] = outBytes;
      return outBytes;
    } catch (_) {
      return await f.readAsBytes();
    }
  }

  String _autoResolveBrandIcon(String name, String iconHint, String cmd) {
    // 1. Prefer valid non-empty bundled Castido OS icon for explicit hint
    final cleanHint = iconHint.trim().toLowerCase();
    if (cleanHint.isNotEmpty) {
      final bundledHint = _resolveBundledAssetPath('assets/icons/$cleanHint.png');
      if (bundledHint.isNotEmpty && File(bundledHint).existsSync() && File(bundledHint).lengthSync() > 0) {
        return bundledHint;
      }
      final direct = CastidoAppsManager.resolveIcon(iconHint);
      if (direct != null && File(direct).existsSync() && File(direct).lengthSync() > 0) {
        return direct;
      }
    }

    // 2. Match specific app/brand names BEFORE generic browser binaries (chromium/firefox)
    final nameLower = name.toLowerCase();
    final lower = '$name $cmd'.toLowerCase();
    final List<String> guesses = [];
    if (nameLower.contains('youtube') || lower.contains('youtube.com')) {
      guesses.add('youtube');
    } else if (nameLower.contains('facebook') || lower.contains('facebook.com')) {
      guesses.add('facebook');
    } else if (nameLower.contains('instagram') || lower.contains('instagram.com')) {
      guesses.add('instagram');
    } else if (nameLower.contains('whatsapp') || lower.contains('whatsapp.com')) {
      guesses.add('whatsapp');
    } else if (nameLower.contains('telegram')) {
      guesses.addAll(['telegram', 'telegram-desktop']);
    } else if (nameLower.contains('quran') || lower.contains('quran.com')) {
      guesses.add('quran');
    } else if (nameLower.contains('maps') || lower.contains('openstreetmap.org')) {
      guesses.add('maps');
    } else if (nameLower.contains('browser') || lower.contains('chromium')) {
      guesses.addAll(['browser', 'chromium', 'chromium-browser', 'google-chrome', 'firefox']);
    } else if (lower.contains('firefox')) {
      guesses.add('firefox');
    } else if (lower.contains('vlc')) {
      guesses.addAll(['vlc', 'media']);
    } else if (lower.contains('mpv') || nameLower.contains('media') || nameLower.contains('music')) {
      guesses.addAll(['media', 'mpv', 'vlc', 'applications-multimedia']);
    } else if (nameLower.contains('terminal')) {
      guesses.addAll(['terminal', 'utilities-terminal', 'xfce4-terminal', 'org.gnome.Terminal', 'xterm-color']);
    } else if (nameLower.contains('setting')) {
      guesses.addAll(['settings', 'preferences-system', 'xfce4-settings', 'org.gnome.Settings']);
    } else if (nameLower.contains('file')) {
      guesses.addAll(['files', 'system-file-manager', 'thunar', 'folder', 'org.gnome.Nautilus']);
    }
    final firstBin = cmd.trim().split(RegExp(r'\s+')).first.split('/').last;
    if (firstBin.isNotEmpty) guesses.add(firstBin);

    for (final g in guesses) {
      final bundled = _resolveBundledAssetPath('assets/icons/$g.png');
      if (bundled.isNotEmpty && File(bundled).existsSync() && File(bundled).lengthSync() > 0) {
        return bundled;
      }
      final p = CastidoAppsManager.resolveIcon(g);
      if (p != null && File(p).existsSync() && File(p).lengthSync() > 0) {
        return p;
      }
    }
    return '';
  }

  Widget _wrapOptionalInstallBadge(Widget child, Map<String, dynamic> app) {
    if (app['showInstallBadge'] != true || app['installed'] != false) {
      return child;
    }
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        child,
        Positioned(
          right: 2,
          bottom: 2,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xE6040A16),
              shape: BoxShape.circle,
              border: Border.all(color: _accentColor, width: 1.2),
            ),
            child: Icon(Icons.download_rounded, size: 12, color: _accentColor),
          ),
        ),
      ],
    );
  }

  Widget _buildAppIconContent(Map<String, dynamic> app, double currentSize) {
    final String iconPath = (app['iconPath'] ?? '').toString().trim();
    Widget fallback = Icon(
      _getIconData(app['icon']),
      size: currentSize * 0.52,
      color: Colors.white,
    );
    Widget inner;
    if (iconPath.startsWith('http://') || iconPath.startsWith('https://')) {
      inner = Image.network(
        iconPath,
        width: currentSize * 0.72,
        height: currentSize * 0.72,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => fallback,
      );
    } else if (iconPath.isNotEmpty && File(iconPath).existsSync()) {
      inner = Image.file(
        File(iconPath),
        width: currentSize * 0.72,
        height: currentSize * 0.72,
        cacheWidth: 160,
        cacheHeight: 160,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => fallback,
      );
    } else {
      return _wrapOptionalInstallBadge(fallback, app);
    }
    final Color refBg = _sampledLogoBgColor ??
        (_gradientColors.isNotEmpty ? _gradientColors.first : _bgColor);
    Color? tintColor;
    final tLower = _iconTint.toLowerCase();
    if (tLower == 'auto') {
      final useDark = _contrastRatio(const Color(0xFF0F172A), refBg) > _contrastRatio(Colors.white, refBg);
      tintColor = useDark ? const Color(0xFF0F172A) : Colors.white;
    } else if (tLower == 'white') {
      tintColor = Colors.white;
    } else if (tLower == 'black') {
      tintColor = Colors.black;
    } else if (tLower.startsWith('#')) {
      tintColor = _parseColor(_iconTint, fallback: Colors.white);
    }

    Widget themed = inner;
    if (tintColor != null) {
      themed = ColorFiltered(
        colorFilter: ColorFilter.mode(tintColor, BlendMode.srcIn),
        child: themed,
      );
    }
    if (_iconOpacity < 0.999) {
      themed = Opacity(opacity: _iconOpacity, child: themed);
    }

    final Widget clipped = _cardShape == 'circle'
        ? ClipOval(child: themed)
        : ClipRRect(
            borderRadius: BorderRadius.circular((_cardRadius - 2).clamp(0.0, 99.0)),
            child: themed,
          );
    return _wrapOptionalInstallBadge(clipped, app);
  }

  IconData _getIconData(String? iconName) {
    switch (iconName?.toLowerCase()) {
      case 'arrow_upward':
      case 'arrow_up': return Icons.arrow_upward_rounded;
      case 'arrow_downward':
      case 'arrow_down': return Icons.arrow_downward_rounded;
      case 'arrow_forward':
      case 'arrow_right': return Icons.arrow_forward_rounded;
      case 'arrow_back':
      case 'arrow_left': return Icons.arrow_back_rounded;
      case 'search': return Icons.search_rounded;
      case 'home': return Icons.home_rounded;
      case 'tv': return Icons.tv_rounded;
      case 'robot': return Icons.smart_toy_rounded;
      case 'terminal': return Icons.terminal_rounded;
      case 'movie': return Icons.movie_filter_rounded;
      case 'settings': return Icons.settings_rounded;
      case 'web': return Icons.language_rounded;
      case 'music': return Icons.music_note_rounded;
      case 'volume': return Icons.volume_up_rounded;
      case 'apps': return Icons.apps_rounded;
      default: return Icons.play_arrow_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncFloatingNavPillState();
    final size = MediaQuery.of(context).size;
    _lastScreenSize = size;
    final selectedApp = _apps.isNotEmpty ? _apps[_selectedIndex] : null;
    final String activeBgImg = _isDefaultWallpaperLocked ? _defaultFixedWallpaperAsset : (_manualWallpaperPath.isNotEmpty ? _manualWallpaperPath : _bgImageUrl);
    _scheduleRenderedBgSample(activeBgImg);

    final BoxDecoration backgroundDecoration = BoxDecoration(
      color: _bgColor,
      gradient: (_gradientColors.length >= 2)
          ? LinearGradient(
              begin: _gradientDirection == 'horizontal' ? Alignment.centerLeft : Alignment.topCenter,
              end: _gradientDirection == 'horizontal' ? Alignment.centerRight : Alignment.bottomCenter,
              colors: _gradientColors,
            )
          : null,
    );

    return Scaffold(
      body: Listener(
        onPointerHover: (_) => _revealNavBar(),
        onPointerDown: (_) => _revealNavBar(),
        child: KeyboardListener(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (KeyEvent event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) return;
            _revealNavBar();

            if (_showDebugConsole) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                setState(() {
                  _showDebugConsole = false;
                  _consoleIsGuestMode = false;
                });
                _focusNode.requestFocus();
              }
              return;
            }

            if (_showRecentWindows) {
              final key = event.logicalKey;
              if (event is KeyDownEvent && (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.backspace)) {
                setState(() => _showRecentWindows = false);
                return;
              }
              if (_recentWindows.isEmpty) return;
              if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.tab) {
                setState(() => _recentSelectedIndex = (_recentSelectedIndex + 1) % _recentWindows.length);
                _scrollRecentCardIntoView(_recentSelectedIndex);
                return;
              }
              if (key == LogicalKeyboardKey.arrowLeft) {
                setState(() => _recentSelectedIndex = (_recentSelectedIndex - 1 + _recentWindows.length) % _recentWindows.length);
                _scrollRecentCardIntoView(_recentSelectedIndex);
                return;
              }
              if (event is KeyDownEvent && (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter)) {
                final w = _recentWindows[_recentSelectedIndex.clamp(0, _recentWindows.length - 1)];
                final id = w['id'] ?? '';
                final title = w['title'] ?? '';
                final fromGuest = _isRecentGuestPointer();
                setState(() => _showRecentWindows = false);
                if (fromGuest && CastidoIsolationManager.isWindowTitleBlockedForGuest(title)) {
                  _triggerPermissionDenied('Restricted Window in Guest Mode');
                  return;
                }
                if (id.isNotEmpty) {
                  Process.run('wmctrl', ['-i', '-a', id]);
                }
                return;
              }
              if (event is KeyDownEvent && key == LogicalKeyboardKey.delete) {
                final w = _recentWindows[_recentSelectedIndex.clamp(0, _recentWindows.length - 1)];
                final id = w['id'] ?? '';
                final title = w['title'] ?? '';
                final fromGuest = _isRecentGuestPointer();
                if (fromGuest) {
                  final ok = _guestManager.config.allowedApps.any((a) => title.toLowerCase().contains(a.toLowerCase()));
                  if (!ok) {
                    _triggerPermissionDenied('Cannot close protected window in Guest Mode');
                    return;
                  }
                }
                if (id.isNotEmpty) {
                  Process.run('wmctrl', ['-i', '-c', id]);
                  setState(() {
                    _recentWindows.removeWhere((x) => (x['id'] ?? '') == id);
                    if (_recentSelectedIndex >= _recentWindows.length && _recentWindows.isNotEmpty) {
                      _recentSelectedIndex = _recentWindows.length - 1;
                    }
                  });
                }
                return;
              }
              return;
            }

            final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
            if (focusedWidget is EditableText) {
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                if (_showEvalSearchBar) setState(() => _showEvalSearchBar = false);
                _focusNode.requestFocus();
              }
              return;
            }

            final isCtrl = HardwareKeyboard.instance.isControlPressed;

            if (event is KeyDownEvent) {
              if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyQ) {
                _devServer.stop();
                exit(0);
              }
              if (event.logicalKey == LogicalKeyboardKey.f12 ||
                  (isCtrl && event.logicalKey == LogicalKeyboardKey.keyD) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyD)) {
                _requestOpenConsole(tab: 'console', forceAdmin: true);
                return;
              }
              if ((isCtrl && event.logicalKey == LogicalKeyboardKey.keyR) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyR)) {
                _loadExternalJsonTheme();
                return;
              }
              if (event.logicalKey == LogicalKeyboardKey.f11 ||
                  (isCtrl && event.logicalKey == LogicalKeyboardKey.keyL) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyL)) {
                setState(() => _showLiveLogs = !_showLiveLogs);
                return;
              }
              if ((isCtrl && event.logicalKey == LogicalKeyboardKey.keyG) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyG)) {
                if (_guestManager.config.enabled) {
                  setState(() => _showGuestQrPopup = !_showGuestQrPopup);
                } else {
_requestOpenConsole(tab: 'guest');
                }
                return;
              }
              if ((_showGuestQrPopup || _showPairingQrPopup) && event.logicalKey == LogicalKeyboardKey.escape) {
                _pairingTvRefreshTimer?.cancel();
                setState(() {
                  _showGuestQrPopup = false;
                  _showPairingQrPopup = false;
                });
                return;
              }
            }

            if (_engineMode == 'eval') {
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                setState(() => _evalSearchQuery = '');
              } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
                if (_evalSearchQuery.isNotEmpty) {
                  setState(() => _evalSearchQuery = _evalSearchQuery.substring(0, _evalSearchQuery.length - 1));
                }
              } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                _rotate(-1);
              } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                _rotate(1);
              } else if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select)) {
                _launchEvalSelected();
              } else if (!isCtrl &&
                  !HardwareKeyboard.instance.isAltPressed &&
                  event.character != null &&
                  event.character!.isNotEmpty &&
                  event.character!.codeUnitAt(0) >= 32) {
                setState(() => _evalSearchQuery += event.character!);
              }
              return;
            }

            if (_engineMode == 'canvas') {
              if (_mathCurve == 'vertical') {
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) _rotate(1);
              } else {
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) _rotate(1);
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select)) {
                if (selectedApp != null) _launchApp(selectedApp);
              }
            }
          },
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                key: _bgSampleKey,
                child: Container(
                  width: size.width,
                  height: size.height,
                  decoration: backgroundDecoration,
                  child: Stack(
                    children: [
                      // Background Video Wallpaper Layer (60fps libmpv Texture)
                      if (_bgVideoUrl.isNotEmpty)
                        Positioned.fill(
                          child: CastidoVideoSurface(
                            key: ValueKey('bg_vid_${_bgVideoUrl}_${_bgVideoMuted}_$_bgVideoLoop'),
                            source: _bgVideoUrl,
                            muted: _bgVideoMuted || _themeAudioMuted,
                            paused: _themeVideoPaused,
                            loop: _bgVideoLoop,
                            opacity: _bgVideoOpacity,
                            fit: _bgVideoFit == 'contain'
                                ? BoxFit.contain
                                : (_bgVideoFit == 'fill' ? BoxFit.fill : BoxFit.cover),
                            shape: 'rectangle',
                            hwAccel: _bgVideoHwAccel,
                            radius: 0.0,
                          ),
                        ),

                      // Background Wallpaper Layer (Supports Adjust / Crop / Zoom)
                      if (activeBgImg.isNotEmpty) _buildWallpaperLayer(activeBgImg),

              // MODE A: Full flutter_eval Script Sandbox Canvas
              if (_engineMode == 'eval')
                Positioned.fill(
                  child: CastidoEvalCanvas(
                    scriptCode: _evalScript,
                    accentColor: _accentColor,
                    searchQuery: _evalSearchQuery,
                    selectedIndex: _evalSelectedIndex,
                    settingsJson: jsonEncode({..._userPrefs, '_sys_wifi_signal': _wifiSignal}),
                    appsJson: jsonEncode(_apps.map((a) => {
                      'name': a['name'],
                      'icon': a['icon'],
                      'iconPath': a['iconPath'] ?? '',
                      'color': _colorHex(a['color'] as Color),
                      'cmd': a['cmd'] ?? '',
                    }).toList()),
                    onSearchChanged: (q) => setState(() => _evalSearchQuery = q),
                    onSelectedIndexChanged: (idx) => setState(() => _evalSelectedIndex = idx),
                    onBridgeTrigger: (action, payload) {
                      _handleOverlayAction({'action': action, 'command': payload}, asGuest: _isRecentGuestPointer());
                    },
                    onEvalError: (err) {
                      setState(() => _lastJsonError = err);
                    },
                  ),
                ),
              if (_engineMode == 'eval' && _showEvalSearchBar && !_showDebugConsole)
                _buildEvalSearchOverlay(),

              // MODE B: Native Fast Declarative Canvas
              if (_engineMode == 'canvas') ...[
                ..._overlays.map((ov) => _buildGenericOverlay(ov, size)),
                if (_apps.isNotEmpty)
                  ...List.generate(_apps.length, (index) {
                    final isSelected = index == _selectedIndex;
                    final pos = _computeItemPosition(index, size);
                    final double scale = isSelected ? _focusedScale : _unfocusedScale;
                    final double opacity = isSelected ? 1.0 : _unfocusedOpacity;
                    final double baseSize = 58.0;
                    final double currentSize = baseSize * scale;

                    return AnimatedPositioned(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      left: pos.dx - (currentSize / 2),
                      top: pos.dy - (currentSize / 2),
                      child: Opacity(
                        opacity: opacity.clamp(0.0, 1.0),
                        child: GestureDetector(
                          onTap: () {
                            final fromGuest = _isRecentGuestPointer();
                            if (isSelected) {
                              _launchApp(_apps[index], asGuest: fromGuest);
                            } else {
                              setState(() => _selectedIndex = index);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: currentSize,
                            height: currentSize,
                            decoration: BoxDecoration(
                              shape: _cardShape == 'circle' ? BoxShape.circle : BoxShape.rectangle,
                              borderRadius: _cardShape == 'circle' ? null : BorderRadius.circular(_cardRadius),
                              color: _cardBgMode.toLowerCase() == 'transparent'
                                  ? Colors.transparent
                                  : (_cardBgMode.toLowerCase() == 'accent'
                                      ? _accentColor.withOpacity(0.18)
                                      : (_cardBgMode.startsWith('#')
                                          ? _parseColor(_cardBgMode, fallback: Colors.transparent)
                                          : (((_apps[index]['iconPath'] ?? '').toString().isNotEmpty)
                                              ? const Color(0xCC0F172A)
                                              : _apps[index]['color']))),
                              border: Border.all(
                                color: isSelected ? Colors.white : Colors.transparent,
                                width: isSelected ? 3.0 : 0.0,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: _apps[index]['color'].withOpacity(0.85),
                                        blurRadius: 30,
                                        spreadRadius: 5,
                                      )
                                    ]
                                  : [],
                            ),
                            child: Center(
                              child: _buildAppIconContent(_apps[index], currentSize),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                if (selectedApp != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: (size.height * _originY) + 52,
                    child: Center(
                      child: Text(
                        selectedApp['name'],
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],

                    ],
                  ),
                ),
              ),
            ),

              // Protected AS-INVENTIONS Vault HUD (Unified Rendered Pixel + WCAG Contrast)
              _buildProtectedLogoHud(size),
              if (_navBarEnabled && !_floatingPillActive && !_showDebugConsole && !_showBootSplash && !_showRecentWindows) _buildAutoHideNavPill(size),
              if (_showRecentWindows && !_showDebugConsole) _buildRecentWindowsOverlay(),
              if (_showVolumeOsd) _buildVolumeOsd(),
              if (_permissionDeniedMsg != null) _buildPermissionDeniedOsd(),
              if (_showGuestQrPopup && !_showDebugConsole)
                CastidoTvQrShowcase(
                  isPairing: false,
                  readOnlyGuest: _guestQrReadOnly,
                  guestManager: _guestManager,
                  profileManager: _profileManager,
                  serverIp: _devServer.localIp,
                  serverPort: _devServer.port,
                  accentColor: _accentColor,
                  onRotateGuestToken: () async {
                    await _guestManager.rotateToken();
                    setState(() {});
                  },
                  onClose: () {
                    setState(() => _showGuestQrPopup = false);
                    _focusNode.requestFocus();
                  },
                ),
              if (_showPairingQrPopup && !_showDebugConsole)
                CastidoTvQrShowcase(
                  isPairing: true,
                  guestManager: _guestManager,
                  profileManager: _profileManager,
                  serverIp: _devServer.localIp,
                  serverPort: _devServer.port,
                  accentColor: _accentColor,
                  onRotateGuestToken: () {},
                  onClose: () {
                    _pairingTvRefreshTimer?.cancel();
                    setState(() => _showPairingQrPopup = false);
                    _focusNode.requestFocus();
                  },
                ),

              // Default-Hidden Live Log Box Overlay
              if (_showLiveLogs && !_showDebugConsole)
                CastidoLiveLogOverlay(
                  accentColor: _accentColor,
                  onClose: () => setState(() => _showLiveLogs = false),
                ),

              // Hidden Developer Console Overlay
              if (_showDebugConsole)
                CastidoDebugConsole(
                  adminToken: _adminToken,
                  guestManager: _guestManager,
                  profileManager: _profileManager,
                  initialTab: _consoleInitialTab,
                  onInstallThemeZip: (zipPath) async {
                    final res = await CastidoThemeInstaller.installFromZipFile(zipPath);
                    _notify(res.message);
                    if (res.ok && res.entry != null) {
                      await _activateVaultOrPresetEntry(res.entry!, closeConsole: true);
                      return null;
                    }
                    return res.ok ? null : res.message;
                  },
                  serverIp: _devServer.localIp,
                  serverPort: _devServer.port,
                  activeThemeId: _activeThemeId,
                  currentThemeName: _themeName,
                  lastError: _lastJsonError,
                  accentColor: _accentColor,
                  activeWallpaperPath: activeBgImg,
                  isDefaultWallpaperLocked: _isDefaultWallpaperLocked,
                  wallpaperFit: _wallpaperFit,
                  wallpaperAlignX: _wallpaperAlignX,
                  wallpaperAlignY: _wallpaperAlignY,
                  wallpaperZoom: _wallpaperZoom,
                  showLiveLogs: _showLiveLogs,
                  hasThemeAudio: _hasThemeAudio,
                  hasThemeVideo: _hasThemeVideo,
                  themeAudioMuted: _themeAudioMuted,
                  themeVideoPaused: _themeVideoPaused,
                  bootSoundVolume: _bootSoundVolume,

                  themeSettingsSchema: _themeSettingsSchema,
                  userPrefs: _userPrefs,
                  onClose: () {
                    setState(() {
                      _showDebugConsole = false;
                      _consoleIsGuestMode = false;
                    });
                    _focusNode.requestFocus();
                    _schedulePreviewAutoCapture();
                  },
                  onReload: () => _loadExternalJsonTheme(),
                  onActivateTheme: (entry) async {
                    final f = File(entry.themeJsonPath);
                    if (await f.exists()) {
                      await _setActiveThemeMeta(entry.id, entry.themeBaseDir, entry.isBuiltIn);
                      await File(resolveCastidoPath('theme.json')).writeAsString(await f.readAsString());
                      setState(() => _manualWallpaperPath = '');
                      await _saveWallpaperConfig();
                      await _loadExternalJsonTheme();
                      setState(() => _showDebugConsole = false);
                      _focusNode.requestFocus();
                    }
                  },
                  onDeleteTheme: (entry) async {
                    final wasActive = (entry.id == _activeThemeId);
                    final ok = await CastidoThemeVault.deleteTheme(entry);
                    if (ok && wasActive) {
                      final fallback = CastidoThemeVault.scanAll()
                          .cast<CastidoThemeEntry?>()
                          .firstWhere((e) => e?.isBuiltIn == true, orElse: () => null);
                      if (fallback != null) {
                        await _activateVaultOrPresetEntry(fallback, closeConsole: false);
                      }
                      _notify("Active Theme Uninstalled — switched to default!");
                    } else {
                      _notify(ok ? "Theme Uninstalled!" : "Cannot delete built-in theme");
                    }
                  },
                  onSetWallpaperUrl: (url) => _applyWallpaperFromInput(url),
                  onUpdateWallpaperAdjust: (fit, ax, ay, zoom) async {
                    if (_isDefaultWallpaperLocked) {
                      _notify("Default UI Wallpaper is Fixed & Locked!");
                      return;
                    }
                    setState(() {
                      _wallpaperFit = fit;
                      _wallpaperAlignX = ax;
                      _wallpaperAlignY = ay;
                      _wallpaperZoom = zoom;
                    });
                    await _saveWallpaperConfig();
                    _notify("Wallpaper Position Saved!");
                  },
                  onClearWallpaper: () async {
                    if (_isDefaultWallpaperLocked) {
                      _notify("Default UI Wallpaper is Fixed & Locked!");
                      return;
                    }
                    setState(() {
                      _manualWallpaperPath = '';
                      _bgImageUrl = '';
                      _wallpaperFit = 'cover';
                      _wallpaperAlignX = 0.0;
                      _wallpaperAlignY = 0.0;
                      _wallpaperZoom = 1.0;
                    });
                    await _saveWallpaperConfig();
                    final wpFile = File(resolveCastidoPath('cached_wallpaper.jpg'));
                    if (wpFile.existsSync()) {
                      wpFile.deleteSync();
                    }
                    _notify("Wallpaper Cleared!");
                  },
                  onToggleThemeAudioMute: (muted) async {
                    setState(() {
                      _themeAudioMuted = muted;
                      _userPrefs['_sys_audio_muted'] = muted;
                    });
                    await _audioEngine.setMuted(muted);
                    await CastidoThemeVault.saveUserPrefs(_activeThemeId, _userPrefs);
                  },
                  onToggleThemeVideoPause: (paused) async {
                    setState(() {
                      _themeVideoPaused = paused;
                      _userPrefs['_sys_video_paused'] = paused;
                    });
                    await CastidoThemeVault.saveUserPrefs(_activeThemeId, _userPrefs);
                  },
                  onUpdateCustomPref: (key, val) async {
                    setState(() {
                      _userPrefs[key] = val;
                    });
                    await CastidoThemeVault.saveUserPrefs(_activeThemeId, _userPrefs);
                  },
                  onSystemAction: (act) => _handleOverlayAction({'action': act}),
                  onToggleLiveLogs: () => setState(() {
                    _showDebugConsole = false;
                    _showLiveLogs = true;
                  }),
                  onGuestChanged: () => setState(() {}),
                  homeAppNames: _apps.map((a) => (a['name'] ?? '').toString()).where((n) => n.isNotEmpty).toList(),
                  isGuestSession: _consoleIsGuestMode,
                  guestAllowThemes: _guestManager.config.allowThemes,
                  onRequestAdminUnlock: () async {
                    await _requestOpenConsole(
                      tab: 'console',
                      asGuest: false,
                      forceAdmin: true,
                      requirePasswordUnlock: true,
                    );
                  },
                  onAppsChanged: () => _loadExternalJsonTheme(),
                  onShowPairingQrOnTv: () {
                    _pairingTvRefreshTimer?.cancel();
                    _pairingTvRefreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
                      if (!mounted || !_showPairingQrPopup) {
                        _pairingTvRefreshTimer?.cancel();
                        return;
                      }
                      setState(() {});
                    });
                    setState(() {
                      _showDebugConsole = false;
                      _showPairingQrPopup = true;
                    });
                  },
                  onShowGuestQrOnTv: () {
                    setState(() {
                      _showDebugConsole = false;
                      _guestQrReadOnly = false;
                      _showGuestQrPopup = true;
                    });
                  },
                  onRunSystemTool: (cmd) {
                    _safeRunShell(cmd, asGuest: _consoleIsGuestMode);
                    _notify("Opening Tool...");
                  },
                  onBootSoundVolumeChanged: (vol) async {
                    setState(() => _bootSoundVolume = vol.clamp(0.0, 1.0));
                    await _saveOsConfig();
                  },
                  onTestBootSound: () {
                    if (_bootSoundVolume <= 0.005) {
                      _notify("Boot Sound is OFF");
                      return;
                    }
                    final chime = _resolveBundledAssetPath('assets/audio/boot_chime.wav');
                    if (chime.isNotEmpty) {
                      _audioEngine.playStartupSound(chime, volume: _bootSoundVolume);
                    }
                  },
                  onTestBatch: (segs, asGuest) => _executeActionBatch(segs, asGuest),
                ),
              if (_showBootSplash) _buildBootSplashOverlay(size),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAutoHideNavPill(Size size) {
    _syncFloatingNavPillState();
    Alignment align = Alignment.bottomCenter;
    EdgeInsets pad = const EdgeInsets.only(bottom: 18);
    switch (_navBarAnchor) {
      case 'bottom-left':
        align = Alignment.bottomLeft;
        pad = const EdgeInsets.only(left: 24, bottom: 18);
        break;
      case 'bottom-right':
        align = Alignment.bottomRight;
        pad = const EdgeInsets.only(right: 24, bottom: 18);
        break;
      case 'top-center':
        align = Alignment.topCenter;
        pad = const EdgeInsets.only(top: 18);
        break;
      case 'bottom-center':
      default:
        align = Alignment.bottomCenter;
        pad = const EdgeInsets.only(bottom: 18);
        break;
    }

    Widget navBtn(IconData icon, String tip, VoidCallback onTap, {Color? tint}) {
      return Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            _revealNavBar();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Icon(icon, size: 20, color: tint ?? Colors.white.withOpacity(0.9)),
          ),
        ),
      );
    }

    Offset anchorCenter;
    switch (_navBarAnchor) {
      case 'bottom-left':
        anchorCenter = Offset(130, size.height - 40);
        break;
      case 'bottom-right':
        anchorCenter = Offset(size.width - 130, size.height - 40);
        break;
      case 'top-center':
        anchorCenter = Offset(size.width / 2, 40);
        break;
      case 'bottom-center':
      default:
        anchorCenter = Offset(size.width / 2, size.height - 40);
        break;
    }

    final double effectiveOpacity = _navBarTempHidden
        ? 0.0
        : ((_showRecentWindows || _navBarVisible)
            ? math.max(_navBarProximity, _navBarVisible ? 1.0 : 0.0)
            : _navBarProximity);

    return Positioned.fill(
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: (ev) {
          final dx = ev.position.dx - anchorCenter.dx;
          final dy = ev.position.dy - anchorCenter.dy;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (_navBarTempHidden) {
            if (dist > 260) {
              setState(() => _navBarTempHidden = false);
            }
            return;
          }
          final double nextProx = dist <= 105
              ? 1.0
              : (dist >= 260 ? 0.0 : (1.0 - (dist - 105) / 155.0));
          if ((nextProx - _navBarProximity).abs() > 0.04) {
            setState(() => _navBarProximity = nextProx);
          }
          if (dist <= 135) _revealNavBar();
        },
        child: Align(
          alignment: align,
          child: Padding(
            padding: pad,
            child: IgnorePointer(
              ignoring: effectiveOpacity < 0.22,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 140),
                opacity: effectiveOpacity.clamp(0.0, 1.0),
                child: MouseRegion(
                  onEnter: (_) => _revealNavBar(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _navBarColor,
                      borderRadius: BorderRadius.circular(_navBarShape == 'rounded' ? 12 : 28),
                      border: Border.all(color: _accentColor.withOpacity(0.55), width: 1.25),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 18),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        navBtn(Icons.arrow_back_rounded, 'Back', () => _handleOsBackAction(asGuest: _isRecentGuestPointer())),
                        navBtn(Icons.home_rounded, 'Castido Home', _bringCastidoHome, tint: _accentColor),
                        navBtn(Icons.layers_rounded, 'Recent Apps', () => _openRecentSwitcher(asGuest: _isRecentGuestPointer())),
                        Container(width: 1, height: 18, color: Colors.white12, margin: const EdgeInsets.symmetric(horizontal: 4)),
                        navBtn(
                          Icons.qr_code_2_rounded,
                          'Guest QR / Console',
                          () {
                            if (_isRecentGuestPointer()) {
                              if (!_guestManager.config.enabled || !_guestManager.config.allowShareQr) {
                                _triggerPermissionDenied('Guest QR Sharing Disabled by TV Owner');
                                return;
                              }
                              setState(() {
                                _showRecentWindows = false;
                                _showDebugConsole = false;
                                _guestQrReadOnly = true;
                                _showGuestQrPopup = true;
                              });
                              return;
                            }
                            _requestOpenConsole(tab: 'guest');
                          },
                          tint: const Color(0xFF38EF7D),
                        ),
                        Container(width: 1, height: 18, color: Colors.white12, margin: const EdgeInsets.symmetric(horizontal: 4)),
                        navBtn(
                          Icons.close_rounded,
                          'Hide until mouse moves away',
                          () => setState(() => _navBarTempHidden = true),
                          tint: Colors.white54,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecentWindowsOverlay() {
    _syncFloatingNavPillState();
    String? resolveFirstIcon(List<String> names) {
      for (final n in names) {
        final p = CastidoAppsManager.resolveIcon(n);
        if (p != null && p.isNotEmpty) return p;
      }
      return null;
    }

    Map<String, dynamic> styleForWindow(String title, String wmClass) {
      final t = '$wmClass $title'.toLowerCase();
      if (t.contains('youtube')) {
        return {
          'icon': Icons.play_circle_fill_rounded,
          'color': const Color(0xFFFF3D57),
          'label': 'YouTube',
          'iconPath': null,
        };
      }
      if (t.contains('firefox')) {
        return {
          'icon': Icons.public_rounded,
          'color': const Color(0xFFFF7A30),
          'label': 'Firefox',
          'iconPath': resolveFirstIcon(['firefox', 'firefox-esr', 'mozilla-firefox']),
        };
      }
      if (t.contains('chrome') || t.contains('chromium') || t.contains('brave')) {
        return {
          'icon': Icons.public_rounded,
          'color': const Color(0xFF38BDF8),
          'label': 'Browser',
          'iconPath': resolveFirstIcon(['chromium', 'chromium-browser', 'google-chrome', 'brave-browser']),
        };
      }
      if (t.contains('nemo') || t.contains('thunar') || t.contains('pcmanfm') || t.contains('nautilus') || t.contains('dolphin') || t.contains('files')) {
        return {
          'icon': Icons.folder_rounded,
          'color': const Color(0xFF38EF7D),
          'label': 'Files',
          'iconPath': resolveFirstIcon(['system-file-manager', 'nemo', 'thunar', 'org.gnome.Nautilus', 'pcmanfm', 'folder']),
        };
      }
      if (t.contains('vlc') || t.contains('mpv') || t.contains('kodi') || t.contains('media')) {
        return {
          'icon': Icons.movie_rounded,
          'color': const Color(0xFFB388FF),
          'label': 'Media',
          'iconPath': resolveFirstIcon(['vlc', 'mpv', 'kodi', 'multimedia-video-player']),
        };
      }
      if (t.contains('gnome-terminal') || t.contains('xfce4-terminal') || t.contains('terminal') || t.contains('xterm') || t.contains('konsole') || t.contains('alacritty') || t.contains('kitty')) {
        return {
          'icon': Icons.terminal_rounded,
          'color': const Color(0xFF00F5D4),
          'label': 'Terminal',
          'iconPath': resolveFirstIcon(['utilities-terminal', 'org.gnome.Terminal', 'gnome-terminal', 'xfce4-terminal']),
        };
      }
      if (t.contains('screenshot')) {
        return {
          'icon': Icons.camera_alt_rounded,
          'color': const Color(0xFFFFC107),
          'label': 'Screenshot',
          'iconPath': resolveFirstIcon(['applets-screenshooter', 'gnome-screenshot', 'org.gnome.Screenshot']),
        };
      }
      if (t.contains('code') || t.contains('vscode')) {
        return {
          'icon': Icons.code_rounded,
          'color': const Color(0xFF3B82F6),
          'label': 'Editor',
          'iconPath': resolveFirstIcon(['vscode', 'code']),
        };
      }
      return {'icon': Icons.window_rounded, 'color': _accentColor, 'label': 'App', 'iconPath': null};
    }

    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showRecentWindows = false),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF040812).withOpacity(0.84),
                const Color(0xFF091326).withOpacity(0.92),
              ],
            ),
          ),
          child: Center(
            child: GestureDetector(
              onTap: () {},
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _accentColor.withOpacity(0.18),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: _accentColor.withOpacity(0.55)),
                                ),
                                child: Icon(Icons.layers_rounded, color: _accentColor, size: 20),
                              ),
                              const SizedBox(width: 12),
                              const Text(
                                'RECENT APPS',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 1.4),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white10,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${_recentWindows.length}',
                                  style: TextStyle(color: _accentColor, fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            tooltip: 'Close Switcher',
                            icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 24),
                            onPressed: () => setState(() => _showRecentWindows = false),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_recentWindows.isEmpty)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 46),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B1426).withOpacity(0.9),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.apps_outage_rounded, color: Colors.white38, size: 44),
                            SizedBox(height: 12),
                            Text('No recent apps open', style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold)),
                            SizedBox(height: 4),
                            Text('Launch an app from Home to switch here', style: TextStyle(color: Colors.white38, fontSize: 12)),
                          ],
                        ),
                      )
                    else
                      SizedBox(
                        height: 312,
                        child: Row(
                          children: [
                            if (_recentWindows.length > 3)
                              Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: IconButton(
                                  icon: const Icon(Icons.chevron_left_rounded, color: Colors.white70, size: 34),
                                  onPressed: () {
                                    setState(() => _recentSelectedIndex = (_recentSelectedIndex - 1 + _recentWindows.length) % _recentWindows.length);
                                    _scrollRecentCardIntoView(_recentSelectedIndex);
                                  },
                                ),
                              ),
                            Expanded(
                              child: ShaderMask(
                                shaderCallback: (Rect rect) => const LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                                  stops: [0.0, 0.035, 0.965, 1.0],
                                ).createShader(rect),
                                blendMode: BlendMode.dstIn,
                                child: ListView.separated(
                                  controller: _recentScrollCtrl,
                                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _recentWindows.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 18),
                                itemBuilder: (_, idx) {
                            final w = _recentWindows[idx];
                            final id = w['id'] ?? '';
                            final wmClass = w['class'] ?? '';
                            final title = w['title'] ?? 'Window';
                            final st = styleForWindow(title, wmClass);
                            final Color cardColor = st['color'] as Color;
                            final IconData cardIcon = st['icon'] as IconData;
                            final String cardLabel = st['label'] as String;
                            final String? cardIconPath = st['iconPath'] as String?;
                            Widget cardLogoWidget(double sz) {
                              if (cardIconPath != null && cardIconPath.isNotEmpty) {
                                return ClipRRect(
                                  borderRadius: BorderRadius.circular(sz * 0.22),
                                  child: Image.file(
                                    File(cardIconPath),
                                    width: sz,
                                    height: sz,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => Icon(cardIcon, color: cardColor, size: sz),
                                  ),
                                );
                              }
                              return Icon(cardIcon, color: cardColor, size: sz);
                            }

                            final bool isCardSelected = idx == _recentSelectedIndex.clamp(0, _recentWindows.length - 1);
                            return InkWell(
                              borderRadius: BorderRadius.circular(24),
                              onTap: () async {
                                final fromGuest = _isRecentGuestPointer();
                                setState(() => _showRecentWindows = false);
                                if (fromGuest && CastidoIsolationManager.isWindowTitleBlockedForGuest(title)) {
                                  _triggerPermissionDenied('Restricted Window in Guest Mode');
                                  return;
                                }
                                if (id.isNotEmpty) {
                                  await Process.run('wmctrl', ['-i', '-a', id]);
                                }
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 245,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      cardColor.withOpacity(isCardSelected ? 0.34 : 0.20),
                                      const Color(0xFF0A1224),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: isCardSelected ? Colors.white : cardColor.withOpacity(0.55),
                                    width: isCardSelected ? 2.4 : 1.3,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: cardColor.withOpacity(isCardSelected ? 0.45 : 0.16),
                                      blurRadius: isCardSelected ? 26 : 16,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
                                      child: Row(
                                        children: [
                                          cardLogoWidget(20),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              cardLabel.toUpperCase(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11.5, letterSpacing: 0.9),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Close App',
                                            constraints: const BoxConstraints(),
                                            padding: const EdgeInsets.all(6),
                                            icon: const Icon(Icons.close_rounded, color: Colors.redAccent, size: 19),
                                            onPressed: () async {
                                              final fromGuest = _isRecentGuestPointer();
                                              if (fromGuest) {
                                                final isAllowed = _guestManager.config.allowedApps.any((a) => title.toLowerCase().contains(a.toLowerCase()));
                                                if (!isAllowed) {
                                                  _triggerPermissionDenied('Cannot close protected window in Guest Mode');
                                                  return;
                                                }
                                              }
                                              if (id.isNotEmpty) {
                                                await Process.run('wmctrl', ['-i', '-c', id]);
                                                if (mounted) {
                                                  setState(() => _recentWindows.removeWhere((x) => (x['id'] ?? '') == id));
                                                }
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: Builder(
                                        builder: (_) {
                                          final snapFile = _snapshotFileForWinId(id);
                                          if (snapFile != null) {
                                            return Container(
                                              margin: const EdgeInsets.symmetric(horizontal: 12),
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(18),
                                                border: Border.all(color: Colors.white12),
                                              ),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(17),
                                                child: Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    Image.file(
                                                      snapFile,
                                                      key: ValueKey('snap_${id}_${snapFile.lastModifiedSync().millisecondsSinceEpoch}'),
                                                      fit: BoxFit.cover,
                                                      filterQuality: FilterQuality.medium,
                                                      isAntiAlias: true,
                                                      gaplessPlayback: true,
                                                      errorBuilder: (_, __, ___) => Center(
                                                        child: cardLogoWidget(44),
                                                      ),
                                                    ),
                                                    Positioned(
                                                      left: 0,
                                                      right: 0,
                                                      bottom: 0,
                                                      child: Container(
                                                        padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                                                        decoration: BoxDecoration(
                                                          gradient: LinearGradient(
                                                            begin: Alignment.topCenter,
                                                            end: Alignment.bottomCenter,
                                                            colors: [
                                                              Colors.transparent,
                                                              Colors.black.withOpacity(0.86),
                                                            ],
                                                          ),
                                                        ),
                                                        child: Text(
                                                          title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          }
                                          return Container(
                                            margin: const EdgeInsets.symmetric(horizontal: 12),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(0.32),
                                              borderRadius: BorderRadius.circular(18),
                                              border: Border.all(color: Colors.white10),
                                            ),
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(16),
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: cardColor.withOpacity(0.16),
                                                    border: Border.all(color: cardColor.withOpacity(0.5)),
                                                  ),
                                                  child: cardLogoWidget(38),
                                                ),
                                                const SizedBox(height: 12),
                                                Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                                  child: Text(
                                                    title,
                                                    maxLines: 2,
                                                    textAlign: TextAlign.center,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      child: Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: cardColor.withOpacity(0.18),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            'TAP TO SWITCH',
                                            style: TextStyle(color: cardColor, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 1.0),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                              ),
                            ),
                            if (_recentWindows.length > 3)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: IconButton(
                                  icon: const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 34),
                                  onPressed: () {
                                    setState(() => _recentSelectedIndex = (_recentSelectedIndex + 1) % _recentWindows.length);
                                    _scrollRecentCardIntoView(_recentSelectedIndex);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _accentColor,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                          ),
                          onPressed: _bringCastidoHome,
                          icon: const Icon(Icons.home_rounded, size: 18),
                          label: const Text('Home', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                        if (_recentWindows.isNotEmpty) ...[
                          const SizedBox(width: 14),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              side: const BorderSide(color: Colors.redAccent),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                            ),
                            onPressed: () async {
                              final fromGuest = _isRecentGuestPointer();
                              final snapshot = List<Map<String, String>>.from(_recentWindows);
                              for (final w in snapshot) {
                                final wid = w['id'] ?? '';
                                final wtitle = w['title'] ?? '';
                                if (wid.isEmpty) continue;
                                if (fromGuest) {
                                  final ok = _guestManager.config.allowedApps.any((a) => wtitle.toLowerCase().contains(a.toLowerCase()));
                                  if (!ok) continue;
                                }
                                await Process.run('wmctrl', ['-i', '-c', wid]);
                              }
                              if (mounted) {
                                setState(() {
                                  if (fromGuest) {
                                    _recentWindows.removeWhere((w) {
                                      final wt = (w['title'] ?? '').toLowerCase();
                                      return _guestManager.config.allowedApps.any((a) => wt.contains(a.toLowerCase()));
                                    });
                                  } else {
                                    _recentWindows.clear();
                                    _showRecentWindows = false;
                                  }
                                });
                              }
                            },
                            icon: const Icon(Icons.clear_all_rounded, size: 18),
                            label: const Text('Close All', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBootSplashOverlay(Size size) {
    return AnimatedBuilder(
      animation: _bootSplashCtrl,
      builder: (context, _) {
        final double t = _bootSplashCtrl.value;

        // Stage 1 (0.00..0.28): Core ignition & light-sweep reveal
        // Stage 2 (0.28..0.72): Living glowing pulse + typography reveal
        // Stage 3 (0.72..1.00): Optical zoom + smooth dissolve to active theme
        final double logoReveal = ((t - 0.02) / 0.24).clamp(0.0, 1.0);
        final double logoEase = Curves.easeOutCubic.transform(logoReveal);

        final double pulseWave = math.sin(((t - 0.22).clamp(0.0, 1.0)) * math.pi * 3.0);
        final double glowPulse = (t > 0.22 && t < 0.78) ? (0.5 + 0.5 * pulseWave) : 0.3;

        final double sweepPos = ((t - 0.08) / 0.44).clamp(0.0, 1.0);
        final bool sweepActive = t >= 0.08 && t <= 0.54;

        final double textReveal = ((t - 0.20) / 0.24).clamp(0.0, 1.0);
        final double textEase = Curves.easeOutCubic.transform(textReveal);

        final double fadeOutRaw = ((t - 0.65) / 0.35).clamp(0.0, 1.0);
        final double overlayOpacity = 1.0 - Curves.easeOutQuart.transform(fadeOutRaw);
        final double exitScale = 1.0 + (0.025 * Curves.easeOutCubic.transform(fadeOutRaw));

        final double logoScale = (0.88 + 0.12 * logoEase) * (1.0 + 0.022 * glowPulse);
        final double ringProgress = ((t - 0.04) / 0.46).clamp(0.0, 1.0);
        final double ringAlpha = (t < 0.55)
            ? Curves.easeOut.transform((t / 0.15).clamp(0.0, 1.0)) * (1.0 - ((t - 0.38) / 0.20).clamp(0.0, 1.0))
            : 0.0;

        Widget logoWidget = Image.asset(
          'assets/images/logo.png',
          width: 96,
          height: 96,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const Icon(Icons.bolt_rounded, color: Color(0xFF00E5FF), size: 72),
        );

        if (sweepActive) {
          final double center = -0.35 + sweepPos * 1.70;
          logoWidget = ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (Rect bounds) {
              return LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: [
                  (center - 0.22).clamp(0.0, 1.0),
                  center.clamp(0.0, 1.0),
                  (center + 0.22).clamp(0.0, 1.0),
                ],
                colors: [
                  Colors.transparent,
                  Colors.white.withOpacity(0.55),
                  Colors.transparent,
                ],
              ).createShader(bounds);
            },
            child: logoWidget,
          );
        }

        return IgnorePointer(
          ignoring: t > 0.65,
          child: Opacity(
            opacity: overlayOpacity.clamp(0.0, 1.0),
            child: Container(
              width: size.width,
              height: size.height,
              color: const Color(0xFF030508),
              child: Transform.scale(
                scale: exitScale,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Ambient Cyan Radial Halo
                    Container(
                      width: 340,
                      height: 340,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            const Color(0xFF00E5FF).withOpacity((0.12 + 0.14 * glowPulse) * logoEase),
                            const Color(0xFF0077FF).withOpacity((0.05 + 0.06 * glowPulse) * logoEase),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 148,
                          height: 148,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (ringAlpha > 0.01)
                                CustomPaint(
                                  size: const Size(140, 140),
                                  painter: _SplashAuraRingPainter(
                                    progress: ringProgress,
                                    alpha: ringAlpha,
                                    rotation: t * math.pi * 2.2,
                                  ),
                                ),
                              Transform.scale(
                                scale: logoScale,
                                child: Opacity(
                                  opacity: logoEase,
                                  child: logoWidget,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Transform.translate(
                          offset: Offset(0, 10 * (1.0 - textEase)),
                          child: Opacity(
                            opacity: textEase,
                            child: Column(
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    const Text(
                                      'CASTIDO',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 5.5,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00E5FF).withOpacity(0.16),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF00E5FF).withOpacity(0.6)),
                                      ),
                                      child: const Text(
                                        '2.0',
                                        style: TextStyle(
                                          color: Color(0xFF00E5FF),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'BY AS-INVENTIONS',
                                  style: TextStyle(
                                    color: const Color(0xFF00E5FF).withOpacity(0.75),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 3.4,
                                  ),
                                ),
                                const SizedBox(height: 22),
                                SizedBox(
                                  width: 132,
                                  height: 2.2,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: (t / 0.65).clamp(0.0, 1.0),
                                      backgroundColor: Colors.white10,
                                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF00E5FF)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProtectedLogoHud(Size size) {
    double? left, right, top, bottom;

    switch (_logoAnchor) {
      case 'top-right': right = 45; top = 30; break;
      case 'center': left = size.width / 2 - 40; top = 40; break;
      case 'bottom-left': left = 45; bottom = 35; break;
      case 'bottom-right': right = 45; bottom = 35; break;
      case 'top-left':
      default: left = 45; top = 30; break;
    }

    Widget logoImage = Image.asset(
      'assets/images/logo.png',
      width: 40,
      height: 40,
      fit: BoxFit.contain,
      errorBuilder: (c, e, s) => const Icon(Icons.bolt_rounded, color: Colors.cyanAccent),
    );

    final Color refBg = _sampledLogoBgColor ??
        (_gradientColors.isNotEmpty ? _gradientColors.first : _bgColor);

    const Color darkInk = Color(0xFF0F172A);
    const Color lightInk = Colors.white;
    final bool useDarkInk = _contrastRatio(darkInk, refBg) > _contrastRatio(lightInk, refBg);
    final Color safeTitleColor = useDarkInk ? darkInk : lightInk;

    final bool accentReadable = _contrastRatio(_accentColor, refBg) >= 3.0;
    final Color safeAccent = accentReadable ? _accentColor : safeTitleColor;

    final List<Shadow> softShadow = [
      Shadow(
        color: useDarkInk ? Colors.white.withOpacity(0.45) : Colors.black.withOpacity(0.35),
        blurRadius: 6,
        offset: const Offset(0, 1),
      ),
    ];

    if (_logoTint == 'auto') {
      logoImage = ColorFiltered(
        colorFilter: ColorFilter.mode(
          accentReadable ? _accentColor : safeTitleColor,
          BlendMode.srcIn,
        ),
        child: logoImage,
      );
    }

    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: GestureDetector(
        onTap: () {
          final now = DateTime.now();
          if (now.difference(_lastLogoTap).inMilliseconds < 1200) {
            _logoTapCount++;
          } else {
            _logoTapCount = 1;
          }
          _lastLogoTap = now;
          if (_isRecentGuestPointer()) {
            _logoTapCount = 0;
            _triggerPermissionDenied('Admin Console Locked for Guest Touchpad');
            return;
          }
          if (_logoTapCount >= 3) {
            _logoTapCount = 0;
            if (_showDebugConsole) {
              setState(() => _showDebugConsole = false);
            } else {
              _requestOpenConsole(tab: 'console');
            }
          }
        },
        child: Opacity(
          opacity: _logoOpacity.clamp(0.80, 1.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              logoImage,
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'CASTIDO',
                        style: TextStyle(
                          color: safeTitleColor,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.5,
                          fontSize: 18,
                          shadows: softShadow,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '2.0',
                        style: TextStyle(
                          color: safeAccent,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          shadows: softShadow,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'BY AS-INVENTIONS',
                    style: TextStyle(
                      color: safeAccent.withOpacity(0.85),
                      letterSpacing: 1.8,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      shadows: softShadow,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashAuraRingPainter extends CustomPainter {
  final double progress;
  final double alpha;
  final double rotation;

  _SplashAuraRingPainter({
    required this.progress,
    required this.alpha,
    required this.rotation,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0xFF00E5FF).withOpacity(0.14 * alpha);
    canvas.drawCircle(center, radius, basePaint);

    final sweepPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi * 1.4,
        colors: [
          Colors.transparent,
          const Color(0xFF00E5FF).withOpacity(0.85 * alpha),
          Colors.white.withOpacity(0.9 * alpha),
        ],
        transform: GradientRotation(rotation),
      ).createShader(rect);

    canvas.drawArc(
      rect,
      rotation,
      math.pi * (0.4 + 1.1 * progress),
      false,
      sweepPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SplashAuraRingPainter old) =>
      old.progress != progress || old.alpha != alpha || old.rotation != rotation;
}

class _MathExprParser {
  final String _s;
  final Map<String, double> _vars;
  int _pos = 0;

  _MathExprParser(this._s, this._vars);

  double parse() => _parseExpr();

  void _skipWs() {
    while (_pos < _s.length && _s[_pos].trim().isEmpty) {
      _pos++;
    }
  }

  double _parseExpr() {
    double left = _parseTerm();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '+') {
        _pos++;
        left += _parseTerm();
      } else if (_pos < _s.length && _s[_pos] == '-') {
        _pos++;
        left -= _parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseTerm() {
    double left = _parseFactor();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '*') {
        _pos++;
        left *= _parseFactor();
      } else if (_pos < _s.length && _s[_pos] == '/') {
        _pos++;
        final right = _parseFactor();
        left = right == 0 ? 0.0 : left / right;
      } else {
        break;
      }
    }
    return left;
  }

  double _parseFactor() {
    _skipWs();
    if (_pos < _s.length && _s[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '(') {
      _pos++;
      final val = _parseExpr();
      _skipWs();
      if (_pos < _s.length && _s[_pos] == ')') _pos++;
      return val;
    }
    if (_pos < _s.length && RegExp(r'[a-zA-Z_]').hasMatch(_s[_pos])) {
      final start = _pos;
      while (_pos < _s.length && RegExp(r'[a-zA-Z0-9_]').hasMatch(_s[_pos])) {
        _pos++;
      }
      final ident = _s.substring(start, _pos);
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '(') {
        _pos++;
        final arg = _parseExpr();
        _skipWs();
        if (_pos < _s.length && _s[_pos] == ')') _pos++;
        switch (ident) {
          case 'sin': return math.sin(arg);
          case 'cos': return math.cos(arg);
          case 'tan': return math.tan(arg);
          case 'sqrt': return arg >= 0 ? math.sqrt(arg) : 0.0;
          case 'abs': return arg.abs();
          default: return 0.0;
        }
      }
      return _vars[ident] ?? 0.0;
    }
    final start = _pos;
    while (_pos < _s.length && RegExp(r'[0-9.]').hasMatch(_s[_pos])) {
      _pos++;
    }
    if (start == _pos) return 0.0;
    return double.tryParse(_s.substring(start, _pos)) ?? 0.0;
  }
}
