import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart' hide Sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';

import 'app_paths.dart';
import 'castido_logger.dart';

class CastidoToolItem {
  final String id;
  final String name;
  final String author;
  final String version;
  final String category;
  final String type; // 'kiosk_extension', 'apt', 'appimage', 'os_utility'
  final String description;
  final String downloadUrl;
  final String package;
  final String sha256;
  final String signatureBase64;
  final String icon;
  final Color accentColor;

  CastidoToolItem({
    required this.id,
    required this.name,
    required this.author,
    required this.version,
    required this.category,
    required this.type,
    required this.description,
    this.downloadUrl = '',
    this.package = '',
    this.sha256 = '',
    this.signatureBase64 = '',
    required this.icon,
    required this.accentColor,
  });

  static Color _parseCol(dynamic hex) {
    try {
      String str = (hex ?? '#00F5D4').toString().replaceFirst('#', '');
      if (str.length == 6) str = 'FF$str';
      return Color(int.parse('0x$str'));
    } catch (_) {
      return const Color(0xFF00F5D4);
    }
  }

  factory CastidoToolItem.fromJson(Map<String, dynamic> j) => CastidoToolItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'Tool').toString(),
        author: (j['author'] ?? 'AS-INVENTIONS').toString(),
        version: (j['version'] ?? '1.0').toString(),
        category: (j['category'] ?? 'Utility').toString(),
        type: (j['type'] ?? 'apt').toString().toLowerCase(),
        description: (j['description'] ?? '').toString(),
        downloadUrl: (j['downloadUrl'] ?? '').toString(),
        package: (j['package'] ?? '').toString(),
        sha256: (j['sha256'] ?? '').toString(),
        signatureBase64: (j['signatureBase64'] ?? '').toString(),
        icon: (j['icon'] ?? 'apps').toString(),
        accentColor: _parseCol(j['accentColor']),
      );
}

class CastidoToolsConfig {
  final Set<String> enabledToolIds;
  CastidoToolsConfig({required this.enabledToolIds});

  Map<String, dynamic> toJson() => {
        'enabledToolIds': enabledToolIds.toList(),
      };

  factory CastidoToolsConfig.fromJson(Map<String, dynamic> j) {
    final list = (j['enabledToolIds'] is List)
        ? (j['enabledToolIds'] as List).map((e) => e.toString()).toSet()
        : <String>{};
    return CastidoToolsConfig(enabledToolIds: list);
  }
}

class CastidoToolsManager {
  // Official Root Public Key baked directly into the OS shell
  static const String officialRootPublicKeyBase64 = 'PJCj8HLI05wDdLVST2aizQVczVAYRfH94RGih+K7TY0=';

  static const String defaultToolsStoreUrl =
      'https://raw.githubusercontent.com/AS-INVENTIONS/Castido_2.0/main/store/tools.json';

  static File get _cfgFile => File(resolveCastidoPath('tools_config.json'));
  static Directory get toolsVaultDir => Directory(resolveCastidoPath('tools_vault'));

  static CastidoToolsConfig loadConfigSync() {
    try {
      if (_cfgFile.existsSync()) {
        final d = jsonDecode(_cfgFile.readAsStringSync());
        if (d is Map<String, dynamic>) return CastidoToolsConfig.fromJson(d);
      }
    } catch (_) {}
    return CastidoToolsConfig(enabledToolIds: {'kiosk_smart_ad_skipper'});
  }

  static Future<void> saveConfig(CastidoToolsConfig cfg) async {
    try {
      await _cfgFile.writeAsString(jsonEncode(cfg.toJson()));
    } catch (_) {}
  }

  static bool isToolInstalled(CastidoToolItem item) {
    if (item.type == 'kiosk_extension' || item.type == 'os_utility') {
      final d = Directory('${toolsVaultDir.path}/${item.id}');
      return d.existsSync() && (File('${d.path}/manifest.json').existsSync() || File('${d.path}/tool.json').existsSync());
    } else if (item.type == 'apt') {
      final bin = item.package.split(' ').first;
      try {
        final r = Process.runSync('which', [bin]);
        return r.exitCode == 0 && r.stdout.toString().trim().isNotEmpty;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Verifies SHA-256 and Ed25519 digital signature of custom tool bundle
  static Future<bool> verifyBundleIntegrity(List<int> bytes, String expectedSha256, String signatureB64) async {
    final computedSha = (await Sha256().hash(bytes)).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    if (expectedSha256.isNotEmpty && computedSha.toLowerCase() != expectedSha256.toLowerCase()) {
      CastidoLogger.error('Integrity error: computed SHA-256 does not match official manifest');
      return false;
    }

    if (signatureB64.isNotEmpty) {
      try {
        final ed = Ed25519();
        final pubBytes = base64.decode(officialRootPublicKeyBase64);
        final sigBytes = base64.decode(signatureB64);
        final ok = await ed.verify(
          expectedSha256.encodeToUtf8(),
          signature: Signature(sigBytes, publicKey: SimplePublicKey(pubBytes, type: KeyPairType.ed25519)),
        );
        if (!ok) {
          CastidoLogger.error('Ed25519 Signature Verification Failed: Untrusted tool bundle rejected!');
          return false;
        }
      } catch (e) {
        CastidoLogger.error('Signature error: $e');
        return false;
      }
    }
    return true;
  }

  static Future<List<CastidoToolItem>> fetchCatalog() async {
    final localJson = File(resolveCastidoPath('store/tools.json'));
    if (localJson.existsSync()) {
      try {
        final d = jsonDecode(localJson.readAsStringSync());
        if (d is Map && d['tools'] is List) {
          return (d['tools'] as List).map((m) => CastidoToolItem.fromJson(m)).toList();
        }
      } catch (_) {}
    }

    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(defaultToolsStoreUrl)).timeout(const Duration(seconds: 8));
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await utf8.decoder.bind(res).join();
        final d = jsonDecode(body);
        if (d is Map && d['tools'] is List) {
          return (d['tools'] as List).map((m) => CastidoToolItem.fromJson(m)).toList();
        }
      }
    } catch (_) {} finally {
      client.close(force: true);
    }
    return [];
  }

  static Future<String?> installCustomToolBundle(CastidoToolItem item, {void Function(double p)? onProgress}) async {
    try {
      List<int>? bytes;
      final localBundle = File(resolveCastidoPath('store/tools_bundles/${item.id}.zip'));
      if (localBundle.existsSync()) {
        bytes = await localBundle.readAsBytes();
      } else if (item.downloadUrl.startsWith('http')) {
        final client = HttpClient();
        try {
          final req = await client.getUrl(Uri.parse(item.downloadUrl)).timeout(const Duration(seconds: 15));
          final res = await req.close();
          if (res.statusCode != 200) return 'Download failed (HTTP ${res.statusCode})';
          bytes = await res.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        } finally {
          client.close(force: true);
        }
      }

      if (bytes == null || bytes.isEmpty) return 'Tool bundle archive not found.';

      final verified = await verifyBundleIntegrity(bytes, item.sha256, item.signatureBase64);
      if (!verified) return 'Security Violation: Ed25519 signature / SHA-256 hash verification failed.';

      final destDir = Directory('${toolsVaultDir.path}/${item.id}');
      if (await destDir.exists()) await destDir.delete(recursive: true);
      await destDir.create(recursive: true);

      final archive = ZipDecoder().decodeBytes(bytes);
      for (final f in archive.files) {
        final cleanName = f.name.replaceAll('\\', '/');
        if (cleanName.contains('..') || cleanName.startsWith('/')) continue;
        final outPath = '${destDir.path}/$cleanName';
        if (f.isFile) {
          final outFile = File(outPath);
          await outFile.parent.create(recursive: true);
          await outFile.writeAsBytes(f.content as List<int>);
        } else {
          await Directory(outPath).create(recursive: true);
        }
      }

      final cfg = loadConfigSync();
      cfg.enabledToolIds.add(item.id);
      await saveConfig(cfg);
      CastidoLogger.success('Installed official verified tool: ${item.name}');
      return null;
    } catch (e) {
      return 'Install error: $e';
    }
  }

  static Future<void> uninstallTool(CastidoToolItem item) async {
    if (item.type == 'kiosk_extension' || item.type == 'os_utility') {
      final d = Directory('${toolsVaultDir.path}/${item.id}');
      if (await d.exists()) await d.delete(recursive: true);
      final cfg = loadConfigSync();
      cfg.enabledToolIds.remove(item.id);
      await saveConfig(cfg);
    }
  }

  static List<String> getEnabledKioskExtensionPaths() {
    final cfg = loadConfigSync();
    final List<String> paths = [];
    if (!toolsVaultDir.existsSync()) return paths;
    for (final id in cfg.enabledToolIds) {
      final extDir = Directory('${toolsVaultDir.path}/$id');
      if (extDir.existsSync() && File('${extDir.path}/manifest.json').existsSync()) {
        paths.add(extDir.path);
      }
    }
    return paths;
  }
}

extension SafeUtf8 on String {
  List<int> encodeToUtf8() => utf8.encode(this);
}
