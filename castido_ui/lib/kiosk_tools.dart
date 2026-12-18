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
  }) {
    final bool kernelEnforced = File('/usr/local/bin/castido-guest-exec').existsSync();
    final String baseDir = kernelEnforced
        ? (Platform.environment['XDG_RUNTIME_DIR'] ?? '/tmp')
        : resolveCastidoPath('kiosk_ext');
    final extDir = Directory(kernelEnforced ? '$baseDir/castido_kiosk_ext' : baseDir);
    if (extDir.existsSync() && FileSystemEntity.isLinkSync(extDir.path)) {
      try { extDir.deleteSync(recursive: false); } catch (_) {}
    }
    if (!extDir.existsSync()) {
      extDir.createSync(recursive: true);
    }

    // ToS-Safe Manifest V3 Extension: NO network request blocking (avoids YouTube anti-adblock freezes).
    // Uses Smart Auto-Skip Assist + Ad-Mute Assist + Shorts/Reels Auto-Scroll.
    final manifest = {
      'manifest_version': 3,
      'name': 'Castido 2.0 Smart TV Kiosk Assist',
      'version': '1.1.0',
      'description': 'Smart Ad-Skipper, Mute Assist & Shorts/Reels Auto-Scroll for Castido Kiosk',
      'content_scripts': [
        {
          'matches': ['*://*.youtube.com/*', '*://*.instagram.com/*'],
          'js': ['content.js'],
          'run_at': 'document_idle',
        }
      ],
    };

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
})();
''';

    File('${extDir.path}${Platform.pathSeparator}manifest.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
    final rulesFile = File('${extDir.path}${Platform.pathSeparator}rules.json');
    if (rulesFile.existsSync()) rulesFile.deleteSync();
    File('${extDir.path}${Platform.pathSeparator}content.js').writeAsStringSync(contentJs);
    return extDir.path;
  }

  static String prepareCommand(
    String rawCmd, {
    required bool adShield,
    required bool shortsAutoScroll,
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
      Directory(profileDir).createSync(recursive: true);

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
      if (adShield || shortsAutoScroll) {
        extPaths.add(syncExtensionFiles(
          adShield: adShield,
          shortsAutoScroll: shortsAutoScroll,
        ));
      }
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
