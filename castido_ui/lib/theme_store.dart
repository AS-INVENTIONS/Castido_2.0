import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'security_guard.dart';
import 'theme_installer.dart';
import 'theme_vault.dart';

class StoreThemeItem {
  final String id;
  final String name;
  final String author;
  final String version;
  final String description;
  final String type; // 'zip' or 'json'
  final String downloadUrl;
  final String scriptUrl;
  final String previewUrl;
  final Color accentColor;
  final List<String> tags;

  StoreThemeItem({
    required this.id,
    required this.name,
    required this.author,
    required this.version,
    required this.description,
    required this.type,
    required this.downloadUrl,
    required this.scriptUrl,
    required this.previewUrl,
    required this.accentColor,
    required this.tags,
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

  factory StoreThemeItem.fromJson(Map<String, dynamic> j) => StoreThemeItem(
        id: CastidoThemeVault.safeId((j['id'] ?? j['name'] ?? 'theme').toString()),
        name: (j['name'] ?? 'Untitled Theme').toString(),
        author: (j['author'] ?? 'Community').toString(),
        version: (j['version'] ?? '1.0').toString(),
        description: (j['description'] ?? '').toString(),
        type: (j['type'] ?? 'zip').toString().toLowerCase(),
        downloadUrl: (j['downloadUrl'] ?? '').toString(),
        scriptUrl: (j['scriptUrl'] ?? '').toString(),
        previewUrl: (j['previewUrl'] ?? '').toString(),
        accentColor: _parseCol(j['accentColor']),
        tags: (j['tags'] is List) ? (j['tags'] as List).map((e) => e.toString()).toList() : [],
      );
}

class CastidoThemeStore {
  static const String defaultStoreUrl =
      'https://raw.githubusercontent.com/AS-INVENTIONS/Castido_2.0/main/store/themes.json';

  static File get _cfgFile => File(resolveCastidoPath('store_config.json'));

  static String loadStoreUrl() {
    try {
      if (_cfgFile.existsSync()) {
        final d = jsonDecode(_cfgFile.readAsStringSync());
        final u = (d['storeUrl'] ?? '').toString().trim();
        if (u.startsWith('http://') || u.startsWith('https://')) return u;
      }
    } catch (_) {}
    return defaultStoreUrl;
  }

  static Future<void> saveStoreUrl(String url) async {
    try {
      await _cfgFile.writeAsString(jsonEncode({'storeUrl': url.trim()}));
    } catch (_) {}
  }

  static Future<List<StoreThemeItem>> fetchCatalog(String url) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final body = await utf8.decoder.bind(res).join();
      final decoded = jsonDecode(body);
      final List rawList = (decoded is Map && decoded['themes'] is List)
          ? decoded['themes'] as List
          : (decoded is List ? decoded : []);
      return rawList
          .whereType<Map>()
          .map((m) => StoreThemeItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } finally {
      client.close(force: true);
    }
  }

  static Future<ThemeInstallResult> downloadAndInstall(
    StoreThemeItem item, {
    void Function(double progress)? onProgress,
  }) async {
    if (!item.downloadUrl.startsWith('https://') && !item.downloadUrl.startsWith('http://')) {
      return ThemeInstallResult(ok: false, message: 'Invalid download URL.');
    }

    // Instant Local Fallback: if bundle already exists locally in store/bundles, install directly!
    final String localCandidate = resolveCastidoPath('store/bundles/${item.id}.zip');
    if (File(localCandidate).existsSync()) {
      CastidoLogger.info('Found local bundle cache for ${item.id}, installing directly...');
      return await CastidoThemeInstaller.installFromZipFile(localCandidate);
    }

    final budget = await CastidoThemeInstaller.computeDynamicBudget();
    final client = HttpClient();

    try {
      if (item.type == 'json') {
        final req = await client.getUrl(Uri.parse(item.downloadUrl)).timeout(const Duration(seconds: 12));
        final res = await req.close();
        if (res.statusCode != 200) return ThemeInstallResult(ok: false, message: 'Download failed (${res.statusCode})');
        final rawJson = await utf8.decoder.bind(res).join();
        if (rawJson.length > CastidoThemeInstaller.maxTextFileBytes) {
          return ThemeInstallResult(ok: false, message: 'Theme JSON exceeds 5MB limit.');
        }
        final parsed = jsonDecode(rawJson);
        if (parsed is! Map) return ThemeInstallResult(ok: false, message: 'Invalid theme JSON.');
        if (parsed['script'] != null) {
          final report = CastidoSecurityGuard.scanScript(parsed['script'].toString());
          if (!report.isSafe) {
            return ThemeInstallResult(ok: false, message: 'SecurityGuard blocked: ${report.violations.join("; ")}');
          }
        }

        final targetDir = Directory('${CastidoThemeVault.vaultRoot}/${item.id}');
        if (!await targetDir.exists()) await targetDir.create(recursive: true);

        if (item.scriptUrl.startsWith('http')) {
          final sReq = await client.getUrl(Uri.parse(item.scriptUrl)).timeout(const Duration(seconds: 12));
          final sRes = await sReq.close();
          if (sRes.statusCode == 200) {
            final scriptCode = await utf8.decoder.bind(sRes).join();
            final report = CastidoSecurityGuard.scanScript(scriptCode);
            if (!report.isSafe) {
              await targetDir.delete(recursive: true);
              return ThemeInstallResult(ok: false, message: 'SecurityGuard blocked script.');
            }
            final relScript = (parsed['scriptFile'] ?? 'scripts/theme.dart').toString();
            if (!relScript.contains('..') && !relScript.startsWith('/')) {
              final sf = File('${targetDir.path}/$relScript');
              await sf.parent.create(recursive: true);
              await sf.writeAsString(scriptCode);
            }
          }
        }

        await File('${targetDir.path}/theme.json').writeAsString(rawJson);
        final all = CastidoThemeVault.scanAll();
        final entry = all.cast<CastidoThemeEntry?>().firstWhere(
              (e) => e?.id == 'vault:${item.id}',
              orElse: () => null,
            );
        CastidoLogger.success('GitHub Store Installed: ${item.name}');
        return ThemeInstallResult(ok: true, message: 'Installed "${item.name}"!', entry: entry);
      }

      // .zip Theme Bundle download with streaming budget guard
      final vaultDir = Directory(CastidoThemeVault.vaultRoot);
      if (!await vaultDir.exists()) await vaultDir.create(recursive: true);
      final tmpZip = File('${vaultDir.path}/.store_${DateTime.now().millisecondsSinceEpoch}.zip');
      final req = await client.getUrl(Uri.parse(item.downloadUrl)).timeout(const Duration(seconds: 15));
      final res = await req.close();
      if (res.statusCode != 200) {
        return ThemeInstallResult(ok: false, message: 'Zip download failed (HTTP ${res.statusCode})');
      }

      final totalLen = res.contentLength;
      if (totalLen > budget.maxExtractBytes) {
        return ThemeInstallResult(ok: false, message: 'Theme exceeds system budget.');
      }

      final sink = tmpZip.openWrite();
      int received = 0;
      try {
        await for (final chunk in res) {
          received += chunk.length;
          if (received > budget.maxExtractBytes) {
            await sink.close();
            if (await tmpZip.exists()) await tmpZip.delete();
            return ThemeInstallResult(ok: false, message: 'Download exceeded system budget.');
          }
          sink.add(chunk);
          if (totalLen > 0) onProgress?.call((received / totalLen).clamp(0.0, 1.0));
        }
        await sink.close();
      } catch (e) {
        try { await sink.close(); } catch (_) {}
        if (await tmpZip.exists()) await tmpZip.delete();
        rethrow;
      }

      final result = await CastidoThemeInstaller.installFromZipFile(tmpZip.path);
      if (await tmpZip.exists()) await tmpZip.delete();
      return result;
    } catch (e) {
      CastidoLogger.error('Store install error: $e');
      return ThemeInstallResult(ok: false, message: 'Store error: $e');
    } finally {
      client.close(force: true);
    }
  }
}

class CastidoThemeStoreView extends StatefulWidget {
  final Color accentColor;
  final Future<void> Function(CastidoThemeEntry entry) onActivateTheme;

  const CastidoThemeStoreView({
    super.key,
    required this.accentColor,
    required this.onActivateTheme,
  });

  @override
  State<CastidoThemeStoreView> createState() => _CastidoThemeStoreViewState();
}

class _CastidoThemeStoreViewState extends State<CastidoThemeStoreView> {
  final TextEditingController _urlCtrl = TextEditingController();
  List<StoreThemeItem> _items = [];
  bool _loading = true;
  String? _error;
  String? _installingId;
  double _progress = 0.0;

  @override
  void initState() {
    super.initState();
    _urlCtrl.text = CastidoThemeStore.loadStoreUrl();
    _load();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await CastidoThemeStore.fetchCatalog(_urlCtrl.text.trim());
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not fetch GitHub Store: $e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _urlCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: 'GitHub Store Index URL (store/themes.json)',
                  labelStyle: const TextStyle(color: Colors.white54, fontSize: 11),
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF090F1D),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.accentColor,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onPressed: _loading
                  ? null
                  : () async {
                      await CastidoThemeStore.saveStoreUrl(_urlCtrl.text);
                      await _load();
                    },
              icon: const Icon(Icons.cloud_sync_rounded, size: 16),
              label: const Text('Fetch', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_loading)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(color: widget.accentColor)),
          )
        else if (_error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.redAccent.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.redAccent.withOpacity(0.6)),
            ),
            child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          )
        else if (_items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(30),
            child: Center(child: Text('No themes listed in store yet.', style: TextStyle(color: Colors.white54))),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: 1.38,
            ),
            itemCount: _items.length,
            itemBuilder: (context, idx) {
              final item = _items[idx];
              final isInstalling = _installingId == item.id;
              return Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: item.accentColor.withOpacity(0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (item.previewUrl.startsWith('http'))
                              Image.network(
                                item.previewUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _fallbackBanner(item),
                              )
                            else
                              _fallbackBanner(item),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: Wrap(
                                spacing: 4,
                                children: item.tags.take(3).map((t) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.72),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: item.accentColor.withOpacity(0.6), width: 0.8),
                                    ),
                                    child: Text(t, style: TextStyle(color: item.accentColor, fontSize: 9, fontWeight: FontWeight.bold)),
                                  );
                                }).toList(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 2),
                          Text('by ${item.author} • v${item.version}', style: const TextStyle(color: Colors.white38, fontSize: 10)),
                          const SizedBox(height: 6),
                          if (isInstalling)
                            LinearProgressIndicator(value: _progress > 0 ? _progress : null, color: widget.accentColor, backgroundColor: Colors.white12)
                          else
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    item.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: widget.accentColor,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                  onPressed: _installingId != null
                                      ? null
                                      : () async {
                                          setState(() {
                                            _installingId = item.id;
                                            _progress = 0.0;
                                          });
                                          final res = await CastidoThemeStore.downloadAndInstall(
                                            item,
                                            onProgress: (p) {
                                              if (mounted) setState(() => _progress = p);
                                            },
                                          );
                                          if (!mounted) return;
                                          setState(() => _installingId = null);
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: res.ok ? const Color(0xFF0F172A) : const Color(0xFF3F0D0D),
                                              content: Text(res.message, style: TextStyle(color: res.ok ? widget.accentColor : Colors.redAccent)),
                                            ),
                                          );
                                          if (res.ok && res.entry != null) {
                                            await widget.onActivateTheme(res.entry!);
                                          }
                                        },
                                  icon: const Icon(Icons.download_rounded, size: 14),
                                  label: const Text('Install', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _fallbackBanner(StoreThemeItem item) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [item.accentColor.withOpacity(0.28), const Color(0xFF050914)],
        ),
      ),
      child: Center(
        child: Icon(Icons.cloud_download_rounded, size: 34, color: item.accentColor.withOpacity(0.85)),
      ),
    );
  }
}
