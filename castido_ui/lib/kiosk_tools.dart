import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'tools_store.dart';

class CastidoKioskBrowserInfo {
  final String? executable;
  final bool isChromiumFamily;
  final String displayName;

  const CastidoKioskBrowserInfo({
    required this.executable,
    required this.isChromiumFamily,
    required this.displayName,
  });
}

class CastidoKioskTools {
  static const String _smartTvUserAgent =
      'Mozilla/5.0 (SMART-TV; Linux; Tizen 6.0) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/4.0 Chrome/94.0.4606.31 TV Safari/537.36';

  static CastidoKioskBrowserInfo detectBrowser() {
    const chromiumCandidates = [
      'chromium',
      'chromium-browser',
      'google-chrome',
      'brave-browser',
    ];
    for (final bin in chromiumCandidates) {
      if (_commandExists(bin)) {
        return CastidoKioskBrowserInfo(
          executable: bin,
          isChromiumFamily: true,
          displayName: '$bin (Kiosk Tools Ready)',
        );
      }
    }
    if (_commandExists('firefox')) {
      return const CastidoKioskBrowserInfo(
        executable: 'firefox',
        isChromiumFamily: false,
        displayName: 'firefox (Fallback — install chromium for Kiosk Tools)',
      );
    }
    return const CastidoKioskBrowserInfo(
      executable: null,
      isChromiumFamily: false,
      displayName: 'No browser detected (install chromium)',
    );
  }

  static bool _commandExists(String bin) {
    try {
      final res = Process.runSync('which', [bin]);
      return res.exitCode == 0 && res.stdout.toString().trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String syncExtensionFiles({
    required bool adShield,
    required bool shortsAutoScroll,
    String toolHookToken = '',
    int serverPort = 2026,
  }) {
    final bool kernelEnforced = File('/usr/local/bin/castido-guest-exec').existsSync();
    Directory extDir;
    if (kernelEnforced && Directory('/var/lib/castido/kiosk_ext').existsSync()) {
      extDir = Directory('/var/lib/castido/kiosk_ext');
    } else if (kernelEnforced) {
      extDir = Directory('/tmp/castido_kiosk_ext_shared');
    } else {
      extDir = Directory(resolveCastidoPath('kiosk_ext'));
    }
    if (extDir.existsSync() && FileSystemEntity.isLinkSync(extDir.path)) {
      try { extDir.deleteSync(recursive: false); } catch (_) {}
    }
    if (!extDir.existsSync()) {
      extDir.createSync(recursive: true);
    }

    // ToS-Safe Manifest V3 Extension: Smart Ad-Skipper + Shorts Auto-Scroll + Secure Tool Bus DOM Map Bridge
    final manifest = {
      'manifest_version': 3,
      'name': 'Castido 2.0 Smart TV Kiosk Assist',
      'version': '1.2.0',
      'description': 'Smart Ad-Skipper, Shorts Auto-Scroll & Preview DOM Map Bridge',
      'host_permissions': ['<all_urls>', '*://127.0.0.1:*/*', '*://localhost:*/*'],
      'background': {'service_worker': 'background.js'},
      'content_scripts': [
        {
          'matches': ['<all_urls>'],
          'js': ['content.js'],
          'run_at': 'document_idle',
        }
      ],
    };

    final safeTok = toolHookToken.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final backgroundJs = '''chrome.runtime.onMessage.addListener((msg) => {
  if (!msg || msg.type !== 'CASTIDO_DOM_LAYOUT') return;
  const tok = '$safeTok';
  if (!tok) return;
  fetch('http://127.0.0.1:$serverPort/api/tools/bus', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Castido-Tool-Token': tok
    },
    body: JSON.stringify({
      channel: 'ui.layout_overlay',
      payload: {
        source: 'chromium_kiosk',
        title: msg.title || 'Browser',
        items: msg.items || []
      }
    })
  }).catch(() => {});
});
''';

    final contentJs = '''(function () {
  if (window.__castidoKioskLoaded) return;
  window.__castidoKioskLoaded = true;

  const AD_SKIP_ASSIST = ${adShield ? 'true' : 'false'};
  const SHORTS_AUTOSCROLL = ${shortsAutoScroll ? 'true' : 'false'};

  function showBadge(text) {
    try {
      if (!document.body) return;
      const el = document.createElement('div');
      el.textContent = text;
      Object.assign(el.style, {
        position: 'fixed',
        right: '18px',
        bottom: '18px',
        zIndex: '2147483647',
        background: 'rgba(8, 15, 30, 0.88)',
        color: '#00E5FF',
        border: '1px solid rgba(0, 229, 255, 0.55)',
        borderRadius: '10px',
        padding: '7px 12px',
        fontFamily: 'system-ui, sans-serif',
        fontSize: '12px',
        fontWeight: '700',
        letterSpacing: '0.6px',
        pointerEvents: 'none',
        transition: 'opacity 0.5s ease',
      });
      document.body.appendChild(el);
      setTimeout(() => { el.style.opacity = '0'; }, 2400);
      setTimeout(() => { el.remove(); }, 3000);
    } catch (_) {}
  }

  const parts = [];
  if (AD_SKIP_ASSIST) parts.push('Ad-Skip Assist ON');
  if (SHORTS_AUTOSCROLL) parts.push('Shorts Auto-Scroll ON');
  if (parts.length > 0) {
    setTimeout(() => showBadge('CASTIDO KIOSK: ' + parts.join(' • ')), 1200);
  }

  // 1. ToS-Safe Smart Ad-Skipper & Mute Assist (clicks visible Skip button & mutes during ad)
  if (AD_SKIP_ASSIST) {
    let savedMuted = null;
    function runAdSkipAssist() {
      try {
        const skipSelectors = [
          '.ytp-skip-ad-button',
          '.ytp-ad-skip-button',
          '.ytp-ad-skip-button-modern',
          '.ytp-ad-skip-button-container button',
          '[id^="skip-button"] button',
          'button[aria-label*="Skip Ad" i]',
          'button[aria-label*="Skip" i].ytp-ad-skip-button-modern',
        ];
        for (const sel of skipSelectors) {
          const btn = document.querySelector(sel);
          if (btn && btn.offsetParent !== null) {
            btn.click();
          }
        }

        const player = document.querySelector('.html5-video-player');
        const video = document.querySelector('video');
        const adActive = player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting'));

        if (adActive && video) {
          if (savedMuted === null) savedMuted = video.muted;
          video.muted = true;
        } else if (!adActive && video && savedMuted !== null) {
          video.muted = savedMuted;
          savedMuted = null;
        }
      } catch (_) {}
    }

    setInterval(runAdSkipAssist, 350);
    const mo = new MutationObserver(runAdSkipAssist);
    mo.observe(document.documentElement, { childList: true, subtree: true });
  }

  // 2. YouTube Shorts & Instagram Reels Auto-Scroll
  if (SHORTS_AUTOSCROLL) {
    let lastAdvanceAt = 0;
    let lastTimeMap = new WeakMap();

    function isShortOrReelPage() {
      const p = location.pathname || '';
      return p.startsWith('/shorts') || p.includes('/reels');
    }

    function advanceNext() {
      const now = Date.now();
      if (now - lastAdvanceAt < 1800) return;
      lastAdvanceAt = now;

      const nextBtn =
        document.querySelector('#navigation-button-down button') ||
        document.querySelector('button[aria-label*="Next video" i]') ||
        document.querySelector('button[aria-label*="Next" i]');
      if (nextBtn) {
        nextBtn.click();
        return;
      }

      const ev = new KeyboardEvent('keydown', {
        key: 'ArrowDown',
        code: 'ArrowDown',
        keyCode: 40,
        which: 40,
        bubbles: true,
        cancelable: true,
      });
      document.dispatchEvent(ev);
      if (document.activeElement) document.activeElement.dispatchEvent(ev);
    }

    setInterval(() => {
      if (!isShortOrReelPage()) return;
      const videos = Array.from(document.querySelectorAll('video'));
      const active = videos.find((v) => {
        const r = v.getBoundingClientRect();
        return !v.paused && r.width > 120 && r.height > 120 && r.top >= -150 && r.bottom <= window.innerHeight + 250;
      });
      if (!active || !isFinite(active.duration) || active.duration < 1.2) return;

      const prevT = lastTimeMap.get(active) || 0;
      const curT = active.currentTime;
      lastTimeMap.set(active, curT);

      const nearEnd = (active.duration - curT) <= 0.25 && curT > 0.5;
      const wrapped = prevT > (active.duration * 0.72) && curT < 0.45;
      if (nearEnd || wrapped) {
        advanceNext();
      }
    }, 180);
  }

  // 3. Lightweight Browser DOM Preview Map Bridge (No passwords, viewport-only <= 24 items)
  let lastLayoutSig = '';
  function collectDomLayout() {
    if (document.visibilityState !== 'visible') return;
    const vw = window.innerWidth || 1280;
    const vh = window.innerHeight || 720;
    const sel = 'input:not([type="password"]), textarea, [role="searchbox"], button, [role="button"], a[href], ytd-rich-item-renderer, ytlr-tile-renderer';
    const els = Array.from(document.querySelectorAll(sel));
    const items = [];
    for (const el of els) {
      if (items.length >= 24) break;
      const r = el.getBoundingClientRect();
      if (r.width < 24 || r.height < 18) continue;
      if (r.right < 0 || r.bottom < 0 || r.left > vw || r.top > vh) continue;
      const style = window.getComputedStyle(el);
      if (style.display === 'none' || style.visibility === 'hidden' || parseFloat(style.opacity || '1') < 0.1) continue;

      const tag = (el.tagName || '').toLowerCase();
      const role = (el.getAttribute('role') || '').toLowerCase();
      const rawLabel = el.getAttribute('aria-label') || el.getAttribute('placeholder') || el.innerText || '';
      const label = rawLabel.replace(/\s+/g, ' ').trim().slice(0, 18);
      if (!label && tag !== 'input' && tag !== 'textarea') continue;

      let kind = 'link';
      let color = '#3B82F6';
      if (tag === 'input' || tag === 'textarea' || role === 'searchbox') {
        kind = 'input';
        color = '#00E5FF';
      } else if (tag === 'ytd-rich-item-renderer' || tag === 'ytlr-tile-renderer') {
        kind = 'video';
        color = '#EF4444';
      } else if (tag === 'button' || role === 'button') {
        kind = 'button';
        color = '#38EF7D';
      }

      const cx = (r.left + r.width / 2) / vw;
      const cy = (r.top + r.height / 2) / vh;
      const nw = Math.min(0.85, r.width / vw);
      const nh = Math.min(0.45, r.height / vh);

      // Skip near-duplicate overlapping elements
      if (items.some(it => Math.hypot(it.x - cx, it.y - cy) < 0.04)) continue;

      items.push({
        kind: kind,
        name: label || 'Search',
        x: Number(cx.toFixed(4)),
        y: Number(cy.toFixed(4)),
        w: Number(nw.toFixed(4)),
        h: Number(nh.toFixed(4)),
        size: Number(Math.max(nw, nh).toFixed(4)),
        shape: 'rounded',
        color: color,
        selected: false
      });
    }
    const sig = items.map(i => i.name + '@' + i.x + ',' + i.y).join('|');
    if (sig !== lastLayoutSig || items.length > 0) {
      lastLayoutSig = sig;
      try {
        chrome.runtime.sendMessage({ type: 'CASTIDO_DOM_LAYOUT', title: document.title || location.hostname, items: items });
      } catch (_) {}
    }
  }

  setInterval(collectDomLayout, 1100);
  setTimeout(collectDomLayout, 900);
})();
''';

    File('${extDir.path}${Platform.pathSeparator}manifest.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
    final rulesFile = File('${extDir.path}${Platform.pathSeparator}rules.json');
    if (rulesFile.existsSync()) rulesFile.deleteSync();
    File('${extDir.path}${Platform.pathSeparator}background.js').writeAsStringSync(backgroundJs);
    File('${extDir.path}${Platform.pathSeparator}content.js').writeAsStringSync(contentJs);
    return extDir.path;
  }

  static String prepareCommand(
    String rawCmd, {
    required bool adShield,
    required bool shortsAutoScroll,
    String toolHookToken = '',
    int serverPort = 2026,
  }) {
    final trimmed = rawCmd.trim();
    if (trimmed.isEmpty) return trimmed;

    final browserLaunchRe = RegExp(
      r'^(chromium|chromium-browser|google-chrome|brave-browser|firefox)\s+(.+)$',
      caseSensitive: false,
    );
    final match = browserLaunchRe.firstMatch(trimmed);
    if (match == null) return trimmed;

    final rest = match.group(2) ?? '';
    final urlMatch = RegExp(r'(https?://[a-zA-Z0-9\-._~:/?#\[\]@!$&()*+,;=%]+)').firstMatch(rest);
    if (urlMatch == null) return trimmed;

    String url = urlMatch.group(1)!;
    final bool wantsKiosk = rest.contains('--kiosk');
    final browser = detectBrowser();

    if (browser.executable == null) {
      CastidoLogger.warn('No browser binary found for: $trimmed');
      return trimmed;
    }

    if (browser.isChromiumFamily) {
      final bool kernelEnforced = File('/usr/local/bin/castido-guest-exec').existsSync();
      final profileDir = kernelEnforced ? '/home/castido_guest/.castido_kiosk_profile' : resolveCastidoPath('kiosk_profile');
      if (!kernelEnforced) {
        Directory(profileDir).createSync(recursive: true);
      }

      final List<String> args = [
        browser.executable!,
        if (wantsKiosk) '--kiosk',
        '--user-data-dir="$profileDir"',
        '--no-first-run',
        '--no-default-browser-check',
        '--disable-infobars',
        '--autoplay-policy=no-user-gesture-required',
      ];

      if (url.contains('youtube.com/tv')) {
        args.add('--user-agent="$_smartTvUserAgent"');
      }

      final List<String> extPaths = [];
      extPaths.add(syncExtensionFiles(
        adShield: adShield,
        shortsAutoScroll: shortsAutoScroll,
        toolHookToken: toolHookToken,
        serverPort: serverPort,
      ));
      // Inject all enabled Official Tools Store extensions
      extPaths.addAll(CastidoToolsManager.getEnabledKioskExtensionPaths());

      if (extPaths.isNotEmpty) {
        args.add('--load-extension="${extPaths.join(",")}"');
      }

      args.add('"$url"');
      final cmdOut = args.join(' ');
      CastidoLogger.info('Kiosk launch (${browser.executable}, AdSkip=$adShield, ShortsAuto=$shortsAutoScroll): $url');
      return cmdOut;
    } else {
      // Isolated Firefox Kiosk profile (won't hijack personal desktop Firefox window)
      final bool kernelEnforced = File('/usr/local/bin/castido-guest-exec').existsSync();
      final ffProfile = kernelEnforced ? '/home/castido_guest/.castido_firefox_profile' : resolveCastidoPath('kiosk_firefox_profile');
      if (!kernelEnforced) {
        Directory(ffProfile).createSync(recursive: true);
      }
      if (url.contains('youtube.com/tv')) {
        url = 'https://www.youtube.com';
      }
      final cmdOut = '${browser.executable} --no-remote -profile "$ffProfile" ${wantsKiosk ? '--kiosk ' : ''}"$url"';
      CastidoLogger.info('Kiosk fallback (${browser.executable} isolated profile): $url');
      return cmdOut;
    }
  }
}
