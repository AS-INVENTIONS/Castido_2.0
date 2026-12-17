import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive_io.dart';

import 'castido_logger.dart';
import 'security_guard.dart';
import 'theme_vault.dart';

class SystemBudget {
  final int memAvailableBytes;
  final int freeDiskBytes;
  final int maxExtractBytes;

  SystemBudget({
    required this.memAvailableBytes,
    required this.freeDiskBytes,
    required this.maxExtractBytes,
  });

  String get summary =>
      'Budget: ${(maxExtractBytes / (1024 * 1024)).toStringAsFixed(0)} MB '
      '(RAM Avail: ${(memAvailableBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB, '
      'Disk Free: ${(freeDiskBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB)';
}

class ThemeInstallResult {
  final bool ok;
  final String message;
  final CastidoThemeEntry? entry;

  ThemeInstallResult({required this.ok, required this.message, this.entry});
}

class CastidoThemeInstaller {
  static const int maxFileCount = 80;
  static const int maxTextFileBytes = 5 * 1024 * 1024; // 5 MB max for JSON/Dart
  static const Set<String> allowedExtensions = {
    '.json',
    '.dart',
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.mp4',
    '.webm',
    '.mp3',
    '.wav',
    '.ogg',
    '.m4a',
    '.html',
    '.css',
  };

  /// Reads real MemAvailable directly from Linux kernel /proc/meminfo & disk space via df
  static Future<SystemBudget> computeDynamicBudget() async {
    int memAvail = 512 * 1024 * 1024;
    try {
      final memText = await File('/proc/meminfo').readAsString();
      final matchAvail = RegExp(r'^MemAvailable:\s+(\d+)\s+kB', multiLine: true).firstMatch(memText);
      final matchTotal = RegExp(r'^MemTotal:\s+(\d+)\s+kB', multiLine: true).firstMatch(memText);
      if (matchAvail != null) {
        memAvail = int.parse(matchAvail.group(1)!) * 1024;
      } else if (matchTotal != null) {
        memAvail = (int.parse(matchTotal.group(1)!) * 1024) ~/ 2;
      }
    } catch (_) {}

    final vaultDir = Directory(CastidoThemeVault.vaultRoot);
    if (!await vaultDir.exists()) await vaultDir.create(recursive: true);

    int diskFree = 1024 * 1024 * 1024;
    try {
      final res = await Process.run('df', ['-B1', vaultDir.path]);
      if (res.exitCode == 0) {
        final lines = res.stdout.toString().trim().split('\n');
        if (lines.length >= 2) {
          final parts = lines.last.trim().split(RegExp(r'\s+'));
          if (parts.length >= 4) {
            final parsed = int.tryParse(parts[3]);
            if (parsed != null && parsed > 0) diskFree = parsed;
          }
        }
      }
    } catch (_) {}

    final int ramCap = math.max(256 * 1024 * 1024, math.min(2 * 1024 * 1024 * 1024, (memAvail * 0.60).toInt()));
    final int diskCap = (diskFree * 0.45).toInt();
    final int finalBudget = math.min(ramCap, diskCap);

    return SystemBudget(
      memAvailableBytes: memAvail,
      freeDiskBytes: diskFree,
      maxExtractBytes: finalBudget,
    );
  }

  static String _ext(String name) {
    final idx = name.lastIndexOf('.');
    return idx == -1 ? '' : name.substring(idx).toLowerCase();
  }

  static Future<ThemeInstallResult> installFromZipFile(String zipPath) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      return ThemeInstallResult(ok: false, message: 'Zip file not found.');
    }

    final budget = await computeDynamicBudget();
    CastidoLogger.info('Installer ${budget.summary}');
    if (budget.freeDiskBytes < 64 * 1024 * 1024 || budget.maxExtractBytes < 16 * 1024 * 1024) {
      return ThemeInstallResult(ok: false, message: 'Insufficient disk space or memory budget.');
    }

    final tmpDir = Directory('${CastidoThemeVault.vaultRoot}/.tmp_${DateTime.now().millisecondsSinceEpoch}');
    InputFileStream? inputStream;

    try {
      await tmpDir.create(recursive: true);
      inputStream = InputFileStream(zipPath);
      final archive = ZipDecoder().decodeStream(inputStream, verify: true, throwOnError: true);

      if (archive.files.isEmpty) {
        return ThemeInstallResult(ok: false, message: 'Empty archive.');
      }
      if (archive.files.length > maxFileCount) {
        return ThemeInstallResult(ok: false, message: 'Too many files (${archive.files.length} > $maxFileCount).');
      }

      int declaredTotal = 0;
      for (final entry in archive.files) {
        final rawName = entry.name.replaceAll('\\', '/');
        if (rawName.startsWith('/') || rawName.contains('..') || rawName.contains(':')) {
          return ThemeInstallResult(ok: false, message: 'Blocked unsafe path (Zip Slip): $rawName');
        }
        if (entry.isFile) {
          final ext = _ext(rawName);
          if (!allowedExtensions.contains(ext)) {
            return ThemeInstallResult(ok: false, message: 'Blocked disallowed file type: $rawName');
          }
          if ((ext == '.json' || ext == '.dart') && entry.size > maxTextFileBytes) {
            return ThemeInstallResult(ok: false, message: 'Text/Script file too large (>5MB): $rawName');
          }
          declaredTotal += entry.size;
        }
      }

      if (declaredTotal > budget.maxExtractBytes) {
        return ThemeInstallResult(
          ok: false,
          message: 'Theme exceeds system budget (${(declaredTotal / (1024 * 1024)).toStringAsFixed(1)} MB).',
        );
      }

      // Stream directly to disk with hard ArchiveLimitException enforcement
      await extractArchiveToDisk(
        archive,
        tmpDir.path,
        throwOnError: true,
        allowAbsoluteSymlinks: false,
        maxSize: budget.maxExtractBytes,
      );
      await inputStream.close();
      inputStream = null;

      // Post-extract verify: reject symlinks + run SecurityGuard on every .dart file
      int actualTotal = 0;
      for (final ent in tmpDir.listSync(recursive: true, followLinks: false)) {
        if (FileSystemEntity.isLinkSync(ent.path)) {
          return ThemeInstallResult(ok: false, message: 'Blocked symbolic link in archive.');
        }
        if (ent is File) {
          final len = await ent.length();
          actualTotal += len;
          if (actualTotal > budget.maxExtractBytes) {
            return ThemeInstallResult(ok: false, message: 'Extracted size exceeded system budget.');
          }
          if (ent.path.toLowerCase().endsWith('.dart')) {
            if (len > maxTextFileBytes) {
              return ThemeInstallResult(ok: false, message: 'Script exceeds 5MB safety limit.');
            }
            final code = await ent.readAsString();
            final report = CastidoSecurityGuard.scanScript(code);
            if (!report.isSafe) {
              return ThemeInstallResult(
                ok: false,
                message: 'SecurityGuard blocked script: ${report.violations.join("; ")}',
              );
            }
          }
        }
      }

      // Locate theme.json (at root OR inside a single wrapper subdirectory)
      Directory sourceRoot = tmpDir;
      File rootThemeJson = File('${tmpDir.path}/theme.json');
      if (!await rootThemeJson.exists()) {
        final topDirs = tmpDir.listSync(followLinks: false).whereType<Directory>().toList();
        final topFiles = tmpDir.listSync(followLinks: false).whereType<File>().toList();
        if (topDirs.length == 1 && topFiles.isEmpty) {
          final nested = File('${topDirs.first.path}/theme.json');
          if (await nested.exists()) {
            sourceRoot = topDirs.first;
            rootThemeJson = nested;
          }
        }
      }

      if (!await rootThemeJson.exists()) {
        return ThemeInstallResult(ok: false, message: 'Invalid theme package: missing theme.json');
      }

      final parsed = jsonDecode(await rootThemeJson.readAsString());
      if (parsed is! Map || (parsed['themeName'] ?? '').toString().trim().isEmpty) {
        return ThemeInstallResult(ok: false, message: 'Invalid theme.json format (missing themeName).');
      }

      final String rawThemeName = parsed['themeName'].toString().trim();
      final String slug = CastidoThemeVault.safeId(rawThemeName.toLowerCase().replaceAll(' ', '_'));
      final String targetId = slug.isEmpty ? 'theme_${DateTime.now().millisecondsSinceEpoch}' : slug;
      final String targetPath = '${CastidoThemeVault.vaultRoot}/$targetId';
      final targetDir = Directory(targetPath);
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }

      if (sourceRoot.path == tmpDir.path) {
        await tmpDir.rename(targetPath);
      } else {
        await sourceRoot.rename(targetPath);
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      }

      final allThemes = CastidoThemeVault.scanAll();
      final installed = allThemes.cast<CastidoThemeEntry?>().firstWhere(
            (e) => e?.id == 'vault:$targetId',
            orElse: () => null,
          );

      CastidoLogger.success('Installed Theme Bundle: $rawThemeName ($targetId)');
      return ThemeInstallResult(
        ok: true,
        message: 'Installed "$rawThemeName" successfully!',
        entry: installed,
      );
    } on ArchiveLimitException catch (e) {
      CastidoLogger.error('Zip Bomb Blocked: $e');
      return ThemeInstallResult(ok: false, message: 'Blocked Zip Bomb / Size limit exceeded!');
    } catch (e) {
      CastidoLogger.error('Install Error: $e');
      return ThemeInstallResult(ok: false, message: 'Install failed: $e');
    } finally {
      try {
        await inputStream?.close();
      } catch (_) {}
      try {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}
