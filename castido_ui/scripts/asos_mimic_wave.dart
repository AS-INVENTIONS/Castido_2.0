import 'dart:convert';
import 'package:flutter/material.dart';

IconData _pickWaveIcon(String hint, String name) {
  final String k = (hint + ' ' + name).toLowerCase();
  if (k.contains('youtube') || k.contains('play') || k.contains('video')) {
    return Icons.play_arrow_rounded;
  }
  if (k.contains('browser') || k.contains('web') || k.contains('chrom') || k.contains('firefox')) {
    return Icons.language_rounded;
  }
  if (k.contains('media') || k.contains('mpv') || k.contains('vlc') || k.contains('movie')) {
    return Icons.movie_filter_rounded;
  }
  if (k.contains('tv') || k.contains('live')) {
    return Icons.tv_rounded;
  }
  if (k.contains('music') || k.contains('audio')) {
    return Icons.music_note_rounded;
  }
  if (k.contains('file') || k.contains('folder')) {
    return Icons.folder_rounded;
  }
  if (k.contains('terminal')) {
    return Icons.terminal_rounded;
  }
  if (k.contains('setting')) {
    return Icons.settings_rounded;
  }
  return Icons.apps_rounded;
}

String _format12hTime() {
  final DateTime now = DateTime.now();
  final int h24 = now.hour;
  final String ampm = h24 >= 12 ? 'PM' : 'AM';
  int h12 = h24 % 12;
  if (h12 == 0) h12 = 12;
  final String minStr = now.minute < 10 ? '0' + now.minute.toString() : now.minute.toString();
  return h12.toString() + ':' + minStr + ' ' + ampm;
}

Widget _buildSideIcon(IconData icon, bool active, dynamic onTapFn) {
  return GestureDetector(
    onTap: onTapFn,
    child: Container(
      width: 46,
      height: 46,
      margin: EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: active ? Color(0xD80077FF) : Colors.transparent,
        border: active ? Border.all(color: Color(0xFF7CE8FF), width: 1.5) : null,
      ),
      child: Icon(
        icon,
        size: 23,
        color: active ? Colors.white : Color(0xCCDBEAFE),
      ),
    ),
  );
}

Widget buildUI(
  double t,
  String query,
  int selectedIdx,
  dynamic trigger,
  String settingsJson,
  String appsJson,
) {
  double glassOpacity = 0.36;
  bool showReflections = true;
  bool showTopBar = true;
  int wifiSignal = -1;

  try {
    final dynamic p = jsonDecode(settingsJson);
    if (p is Map) {
      if (p['glassOpacity'] is num) glassOpacity = (p['glassOpacity'] as num).toDouble().clamp(0.15, 0.85);
      if (p['showReflections'] == false) showReflections = false;
      if (p['showTopUtilityBar'] == false) showTopBar = false;
      if (p['_sys_wifi_signal'] is num) wifiSignal = (p['_sys_wifi_signal'] as num).toInt();
    }
  } catch (_) {}

  final List<String> names = [];
  final List<String> icons = [];
  final List<String> iconPaths = [];
  final List<String> cmds = [];
  final List<int> origIdx = [];

  names.add('Apps');
  icons.add('apps');
  iconPaths.add('');
  cmds.add('__OPEN_APPS__');
  origIdx.add(-1);

  try {
    final dynamic parsed = jsonDecode(appsJson);
    if (parsed is List) {
      for (int i = 0; i < parsed.length; i++) {
        final dynamic item = parsed[i];
        if (item is Map) {
          names.add((item['name'] ?? 'App').toString());
          icons.add((item['icon'] ?? 'apps').toString());
          iconPaths.add((item['iconPath'] ?? '').toString());
          cmds.add((item['cmd'] ?? '').toString());
          origIdx.add(i);
        }
      }
    }
  } catch (_) {}

  final String q = query.trim().toLowerCase();
  final List<int> visibleList = [];
  for (int i = 0; i < names.length; i++) {
    if (q.isEmpty || names[i].toLowerCase().contains(q)) {
      visibleList.add(i);
    }
  }

  final int addTileIdx = names.length;
  names.add('Add');
  icons.add('add');
  iconPaths.add('');
  cmds.add('__OPEN_APPS__');
  origIdx.add(-2);
  if (q.isEmpty) visibleList.add(addTileIdx);

  const int pageSize = 8;
  final int totalCards = visibleList.length;
  final int totalPages = totalCards == 0 ? 1 : ((totalCards - 1) ~/ pageSize) + 1;
  final int safeSel = totalCards > 0 ? (selectedIdx % totalCards) : 0;
  final int curPage = safeSel ~/ pageSize;
  final int pageStart = curPage * pageSize;
  int pageEnd = pageStart + pageSize;
  if (pageEnd > totalCards) pageEnd = totalCards;

  final int glassA = (glassOpacity * 255.0).round().clamp(30, 220);
  final Color idleGlass = Color((glassA << 24) | 0x0D1F45);
  final Color activeGlass = Color(0xCC0066EE);
  final String timeTxt = _format12hTime();

  final List<Widget> cardCols = [];
  for (int pos = pageStart; pos < pageEnd; pos++) {
    final int idx = visibleList[pos];
    final String appName = names[idx];
    final String appIcon = icons[idx];
    final String appIconPath = iconPaths[idx];
    final String appCmd = cmds[idx];
    final int realAppIdx = origIdx[idx];
    final bool isSelected = (pos == safeSel);

    Widget tileGraphic;
    if (realAppIdx == -2) {
      tileGraphic = Icon(Icons.add_rounded, size: 36, color: Colors.white);
    } else if (realAppIdx == -1) {
      tileGraphic = Icon(Icons.grid_view_rounded, size: 34, color: Colors.white);
    } else if (appIconPath.isNotEmpty) {
      final String iconUrl = 'http://127.0.0.1:2026/api/app_icon?index=' + realAppIdx.toString() + '&opacity=1.0';
      tileGraphic = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image(
          image: NetworkImage(iconUrl),
          width: 42,
          height: 42,
          fit: BoxFit.contain,
        ),
      );
    } else {
      tileGraphic = Icon(_pickWaveIcon(appIcon, appName), size: 34, color: Colors.white);
    }

    final Widget cardBox = GestureDetector(
      onTap: () {
        if (!isSelected) {
          trigger('select_idx', pos.toString());
          return;
        }
        if (appCmd == '__OPEN_APPS__') {
          trigger('open_tab', 'apps');
        } else if (appCmd == '__OPEN_SETTINGS__' || appName.toLowerCase() == 'settings') {
          trigger('open_tab', 'settings');
        } else if (realAppIdx >= 0) {
          trigger('batch', jsonEncode([{'action': 'launch_app', 'name': appName}]));
        }
      },
      child: Container(
        padding: EdgeInsets.all(isSelected ? 4 : 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: isSelected ? Color(0x4A0099FF) : Colors.transparent,
        ),
        child: Container(
          width: 124,
          height: 98,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: isSelected ? activeGlass : idleGlass,
            border: Border.all(
              color: isSelected ? Color(0xFF70EEFF) : Color(0x5293C5FD),
              width: isSelected ? 2.4 : 1.1,
            ),
          ),
          child: Stack(
            children: [
              // Subtle top glass edge highlight
              Positioned(
                left: 14,
                right: 14,
                top: 2,
                child: Container(
                  height: 2,
                  decoration: BoxDecoration(
                    color: Color(isSelected ? 0x66FFFFFF : 0x32FFFFFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    tileGraphic,
                    SizedBox(height: 8),
                    Text(
                      appName.length > 12 ? appName.substring(0, 12) : appName,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    cardCols.add(
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            cardBox,
            if (showReflections) ...[
              SizedBox(height: 3),
              Container(
                width: 112,
                height: 7,
                decoration: BoxDecoration(
                  color: Color(isSelected ? 0x3A0088FF : 0x220E224A),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              SizedBox(height: 2),
              Container(
                width: 100,
                height: 6,
                decoration: BoxDecoration(
                  color: Color(isSelected ? 0x1E0088FF : 0x120E224A),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  final int dotDisplayCount = totalPages < 3 ? 3 : totalPages;
  final List<Widget> dots = [];
  for (int d = 0; d < dotDisplayCount; d++) {
    final bool dotActive = (d == curPage);
    dots.add(
      Container(
        width: dotActive ? 8 : 6,
        height: dotActive ? 8 : 6,
        margin: EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: dotActive ? Colors.white : Color(0x55CBD5E1),
        ),
      ),
    );
  }

  void launchCategory(String keyword) {
    for (int i = 0; i < names.length; i++) {
      if (origIdx[i] >= 0 && names[i].toLowerCase().contains(keyword)) {
        trigger('batch', jsonEncode([{'action': 'launch_app', 'name': names[i]}]));
        return;
      }
    }
    trigger('debug', '');
  }

  return Stack(
    children: [
      // 1. Top-Right Utility & Clock Cluster
      if (showTopBar)
        Positioned(
          top: 28,
          right: 38,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (q.isNotEmpty)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  margin: EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: Color(0x8808142C),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Color(0xFF00A3FF), width: 1.2),
                  ),
                  child: Text(
                    'Search: ' + q,
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              GestureDetector(
                onTap: () => trigger('focus_search', ''),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Icon(Icons.search_rounded, color: Colors.white, size: 23),
                ),
              ),
              GestureDetector(
                onTap: () => trigger('open_tab', 'settings'),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Icon(Icons.settings_outlined, color: Colors.white, size: 22),
                ),
              ),
              GestureDetector(
                onTap: () => trigger('launch_cmd', 'nm-connection-editor || xfce4-terminal -e nmtui'),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        width: 3.5,
                        height: 6,
                        margin: EdgeInsets.only(right: 2),
                        decoration: BoxDecoration(
                          color: wifiSignal < 0
                              ? Color(0x99EF4444)
                              : (wifiSignal > 100
                                  ? Color(0xFF38EF7D)
                                  : (wifiSignal >= 1 ? Colors.white : Color(0x44FFFFFF))),
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                      Container(
                        width: 3.5,
                        height: 10,
                        margin: EdgeInsets.only(right: 2),
                        decoration: BoxDecoration(
                          color: wifiSignal < 0
                              ? Color(0x44EF4444)
                              : (wifiSignal > 100
                                  ? Color(0xFF38EF7D)
                                  : (wifiSignal >= 25 ? Colors.white : Color(0x44FFFFFF))),
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                      Container(
                        width: 3.5,
                        height: 14,
                        margin: EdgeInsets.only(right: 2),
                        decoration: BoxDecoration(
                          color: wifiSignal < 0
                              ? Color(0x44EF4444)
                              : (wifiSignal > 100
                                  ? Color(0xFF38EF7D)
                                  : (wifiSignal >= 50 ? Colors.white : Color(0x44FFFFFF))),
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                      Container(
                        width: 3.5,
                        height: 18,
                        decoration: BoxDecoration(
                          color: wifiSignal < 0
                              ? Color(0x44EF4444)
                              : (wifiSignal > 100
                                  ? Color(0xFF38EF7D)
                                  : (wifiSignal >= 75 ? Colors.white : Color(0x44FFFFFF))),
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                      SizedBox(width: 5),
                      Text(
                        wifiSignal < 0
                            ? 'OFF'
                            : (wifiSignal > 100 ? 'LAN' : wifiSignal.toString() + '%'),
                        style: TextStyle(
                          color: wifiSignal < 0
                              ? Color(0xCCEF4444)
                              : (wifiSignal > 100 ? Color(0xFF38EF7D) : Color(0xCCFFFFFF)),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 18,
                color: Color(0x55FFFFFF),
                margin: EdgeInsets.symmetric(horizontal: 12),
              ),
              Text(
                timeTxt,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),

      // 2. Left Floating Vertical Glass Dock Pill
      Positioned(
        left: 22,
        top: 175,
        child: Container(
          width: 64,
          padding: EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: Color(0x5C09193A),
            border: Border.all(color: Color(0x5560A5FA), width: 1.2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSideIcon(Icons.home_rounded, true, () => trigger('search', '')),
              _buildSideIcon(Icons.grid_view_rounded, false, () => trigger('open_tab', 'apps')),
              _buildSideIcon(Icons.play_arrow_rounded, false, () => launchCategory('youtube')),
              _buildSideIcon(Icons.tv_rounded, false, () => launchCategory('browser')),
              _buildSideIcon(Icons.music_note_rounded, false, () => launchCategory('media')),
              _buildSideIcon(Icons.more_horiz_rounded, false, () => trigger('debug', '')),
            ],
          ),
        ),
      ),

      // 3. Bottom Horizontal Frosted Glass Dock + Mirror Reflections + ● ○ ○ Dots
      Positioned(
        left: 0,
        right: 0,
        bottom: 18,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: cardCols,
              ),
              SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: dots,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
