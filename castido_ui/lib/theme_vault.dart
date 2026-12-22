import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'app_paths.dart';

class CastidoThemeEntry {
  final String id;
  final String name;
  final String mode;
  final String themeJsonPath;
  final String themeBaseDir;
  final bool isBuiltIn;
  final String previewImagePath;
  final Color accentColor;
  final List<Color> bgColors;
  final bool hasVideo;
  final bool hasAudio;

  CastidoThemeEntry({
    required this.id,
    required this.name,
    required this.mode,
    required this.themeJsonPath,
    required this.themeBaseDir,
    required this.isBuiltIn,
    required this.previewImagePath,
    required this.accentColor,
    required this.bgColors,
    required this.hasVideo,
    required this.hasAudio,
  });
}

class CastidoThemeVault {
  static String get vaultRoot => resolveCastidoPath('themes_vault');
  static String get prefsRoot => resolveCastidoPath('themes_vault/.prefs');
  static String get previewsRoot => resolveCastidoPath('themes_vault/.previews');

  static String safeId(String id) {
    return id.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  }

  static String resolveThemeAsset(String baseDir, String rawPath) {
    final clean = rawPath.trim();
    if (clean.isEmpty || clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    if (clean.startsWith('/')) return clean;
    if (baseDir.isNotEmpty) {
      final candidate = '$baseDir${Platform.pathSeparator}$clean';
      if (File(candidate).existsSync()) return candidate;
    }
    final resolved = resolveCastidoPath(clean);
    if (File(resolved).existsSync()) return resolved;
    // Preserve bundled Flutter asset keys (e.g. assets/images/wallpaper.png)
    if (clean.startsWith('assets/')) return clean;
    return resolved;
  }

  static String getPreviewSavePath(String themeId, String themeBaseDir, bool isBuiltIn) {
    if (!isBuiltIn && themeBaseDir.isNotEmpty) {
      return '$themeBaseDir${Platform.pathSeparator}preview.png';
    }
    final dir = Directory(previewsRoot);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return '$previewsRoot${Platform.pathSeparator}${safeId(themeId)}.png';
  }

  static Color _parseColor(dynamic hex, Color fallback) {
    if (hex == null) return fallback;
    try {
      String str = hex.toString().replaceFirst('#', '');
      if (str.length == 6) str = 'FF$str';
      return Color(int.parse('0x$str'));
    } catch (_) {
      return fallback;
    }
  }

  static CastidoThemeEntry? _parseEntry({
    required String id,
    required File jsonFile,
    required String baseDir,
    required bool isBuiltIn,
  }) {
    try {
      final raw = jsonDecode(jsonFile.readAsStringSync());
      if (raw is! Map) return null;

      final String name = (raw['themeName'] ?? id).toString();
      final String mode = (raw['mode'] == 'eval' ||
              (raw['script']?.toString().isNotEmpty ?? false) ||
              (raw['scriptFile']?.toString().isNotEmpty ?? false))
          ? 'eval'
          : 'canvas';
      final Color accent = _parseColor(raw['accentColor'], const Color(0xFF00E5FF));

      final List<Color> bgColors = [];
      final bg = raw['background'];
      bool hasVideo = false;
      bool hasAudio = false;
      String bgImg = '';

      if (bg is Map) {
        if (bg['gradientColors'] is List) {
          for (final c in (bg['gradientColors'] as List)) {
            bgColors.add(_parseColor(c, const Color(0xFF0F172A)));
          }
        }
        if (bgColors.isEmpty && bg['color'] != null) {
          bgColors.add(_parseColor(bg['color'], const Color(0xFF030508)));
        }
        final vid = (bg['video'] ?? (bg['type'] == 'video' ? (bg['source'] ?? '') : '')).toString();
        if (vid.isNotEmpty) {
          hasVideo = true;
          if (bg['muted'] == false) hasAudio = true;
        }
        bgImg = (bg['image'] ?? '').toString();
      }
      if (bgColors.isEmpty) bgColors.addAll([const Color(0xFF030712), const Color(0xFF0F172A)]);

      if (raw['overlays'] is List) {
        for (final ov in (raw['overlays'] as List)) {
          if (ov is Map && (ov['type'] == 'video' || ov['type'] == 'video_player')) {
            hasVideo = true;
            if (ov['muted'] == false) hasAudio = true;
          }
        }
      }

      if ((raw['startupSound']?.toString().isNotEmpty ?? false) ||
          (raw['bgAudio']?.toString().isNotEmpty ?? false)) {
        hasAudio = true;
      }

      // Hybrid preview lookup: explicit preview -> preview.png/.jpg -> captured preview -> bg image
      String previewPath = '';
      final candidates = <String>[
        if (raw['preview'] != null) resolveThemeAsset(baseDir, raw['preview'].toString()),
        '$baseDir${Platform.pathSeparator}preview.png',
        '$baseDir${Platform.pathSeparator}preview.jpg',
        '$baseDir${Platform.pathSeparator}thumbnail.png',
        if (isBuiltIn) '$previewsRoot${Platform.pathSeparator}${safeId(id)}.png',
        if (bgImg.isNotEmpty && !bgImg.startsWith('http')) resolveThemeAsset(baseDir, bgImg),
      ];
      for (final p in candidates) {
        if (p.isNotEmpty && File(p).existsSync()) {
          previewPath = p;
          break;
        }
      }

      return CastidoThemeEntry(
        id: id,
        name: name,
        mode: mode,
        themeJsonPath: jsonFile.path,
        themeBaseDir: baseDir,
        isBuiltIn: isBuiltIn,
        previewImagePath: previewPath,
        accentColor: accent,
        bgColors: bgColors,
        hasVideo: hasVideo,
        hasAudio: hasAudio,
      );
    } catch (_) {
      return null;
    }
  }

  static List<CastidoThemeEntry> scanAll() {
    final List<CastidoThemeEntry> list = [];

    // 1. Installed Vault Themes (themes_vault/<id>/theme.json)
    final vDir = Directory(vaultRoot);
    if (vDir.existsSync()) {
      final dirs = vDir.listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final d in dirs) {
        final name = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.startsWith('.')) continue;
        final tj = File('${d.path}${Platform.pathSeparator}theme.json');
        if (tj.existsSync()) {
          final entry = _parseEntry(
            id: 'vault:$name',
            jsonFile: tj,
            baseDir: d.path,
            isBuiltIn: false,
          );
          if (entry != null) list.add(entry);
        }
      }
    }

    // 2. Built-in Presets (themes/*.json)
    final tDir = Directory(resolveCastidoPath('themes'));
    if (tDir.existsSync()) {
      final files = tDir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final fname = f.uri.pathSegments.last;
        final entry = _parseEntry(
          id: 'builtin:$fname',
          jsonFile: f,
          baseDir: getCastidoBaseDir(),
          isBuiltIn: true,
        );
        if (entry != null) list.add(entry);
      }
    }

    return list;
  }

  static Map<String, dynamic> loadUserPrefs(String themeId) {
    try {
      final f = File('$prefsRoot${Platform.pathSeparator}${safeId(themeId)}.json');
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return {};
  }

  static Future<void> saveUserPrefs(String themeId, Map<String, dynamic> prefs) async {
    try {
      final dir = Directory(prefsRoot);
      if (!await dir.exists()) await dir.create(recursive: true);
      final f = File('$prefsRoot${Platform.pathSeparator}${safeId(themeId)}.json');
      await f.writeAsString(jsonEncode(prefs));
    } catch (_) {}
  }

  static Future<bool> deleteTheme(CastidoThemeEntry entry) async {
    if (entry.isBuiltIn) return false;
    try {
      final d = Directory(entry.themeBaseDir);
      if (await d.exists()) await d.delete(recursive: true);
      final pf = File('$prefsRoot${Platform.pathSeparator}${safeId(entry.id)}.json');
      if (await pf.exists()) await pf.delete();
      return true;
    } catch (_) {
      return false;
    }
  }
}
