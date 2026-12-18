import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'castido_logger.dart';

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
          displayName: '$bin (Extension Shield Ready)',
        );
      }
    }
    if (_commandExists('firefox')) {
      return const CastidoKioskBrowserInfo(
        executable: 'firefox',
        isChromiumFamily: false,
        displayName: 'firefox (Fallback — install chromium for Ad-Shield)',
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
    final extDir = Directory(resolveCastidoPath('kiosk_ext'));
    if (!extDir.existsSync()) {
      extDir.createSync(recursive: true);
    }

    final manifest = {
      'manifest_version': 3,
      'name': 'Castido 2.0 Smart TV Kiosk Shield',
      'version': '1.0.0',
      'description': 'OS-level Ad-Shield and Shorts/Reels Auto-Scroll for Castido Kiosk',
      'permissions': ['declarativeNetRequest'],
      'host_permissions': [
        '*://*.youtube.com/*',
        '*://*.googlevideo.com/*',
        '*://*.doubleclick.net/*',
        '*://*.googlesyndication.com/*',
        '*://*.googleadservices.com/*',
        '*://*.instagram.com/*',
      ],
      'declarative_net_request': {
        'rule_resources': [
          {
            'id': 'castido_ad_rules',
            'enabled': adShield,
            'path': 'rules.json',
          }
        ]
      },
      'content_scripts': [
        {
          'matches': ['*://*.youtube.com/*', '*://*.instagram.com/*'],
          'js': ['content.js'],
          'run_at': 'document_idle',
        }
      ],
    };

    final rules = adShield
        ? [
            {
              'id': 1,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||doubleclick.net^',
                'resourceTypes': ['script', 'xmlhttprequest', 'sub_frame', 'image']
              }
            },
            {
              'id': 2,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||googlesyndication.com^',
                'resourceTypes': ['script', 'xmlhttprequest', 'sub_frame', 'image']
              }
            },
            {
              'id': 3,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||googleadservices.com^',
                'resourceTypes': ['script', 'xmlhttprequest', 'sub_frame', 'image']
              }
            },
            {
              'id': 4,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||youtube.com/pagead/',
                'resourceTypes': ['script', 'xmlhttprequest', 'sub_frame', 'image', 'other']
              }
            },
            {
              'id': 5,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||youtube.com/api/stats/ads',
                'resourceTypes': ['xmlhttprequest', 'ping', 'other']
              }
            },
            {
              'id': 6,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||youtube.com/ptracking',
                'resourceTypes': ['xmlhttprequest', 'ping', 'other']
              }
            },
            {
              'id': 7,
              'priority': 1,
              'action': {'type': 'block'},
              'condition': {
                'urlFilter': '||youtube.com/get_midroll_info',
                'resourceTypes': ['xmlhttprequest', 'other']
              }
            },
          ]
        : <Map<String, dynamic>>[];

    final contentJs = '''(function () {
  if (window.__castidoKioskLoaded) return;
  window.__castidoKioskLoaded = true;

  const AD_SHIELD = ${adShield ? 'true' : 'false'};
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
  if (AD_SHIELD) parts.push('Ad-Shield ON');
  if (SHORTS_AUTOSCROLL) parts.push('Shorts Auto-Scroll ON');
  if (parts.length > 0) {
    setTimeout(() => showBadge('CASTIDO KIOSK: ' + parts.join(' • ')), 1200);
  }

  if (AD_SHIELD) {
    const style = document.createElement('style');
    style.textContent = [
      'ytd-ad-slot-renderer',
      'ytd-banner-promo-renderer',
      'ytd-in-feed-ad-layout-renderer',
      'ytd-promoted-sparkles-web-renderer',
      'ytd-display-ad-renderer',
      '.ytp-ad-overlay-container',
      '.ytp-ad-image-overlay',
      '#masthead-ad',
      'ytlr-ad-overlay-renderer',
      '{ display: none !important; }'
    ].join(', ');
    (document.head || document.documentElement).appendChild(style);

    let savedMuted = null;
    function runAdShield() {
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
          if (isFinite(video.duration) && video.duration > 0.4) {
            video.currentTime = Math.max(0, video.duration - 0.08);
          } else {
            video.playbackRate = 16.0;
          }
        } else if (!adActive && video && savedMuted !== null) {
          video.muted = savedMuted;
          video.playbackRate = 1.0;
          savedMuted = null;
        }
      } catch (_) {}
    }

    setInterval(runAdShield, 320);
    const mo = new MutationObserver(runAdShield);
    mo.observe(document.documentElement, { childList: true, subtree: true });
  }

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
    File('${extDir.path}${Platform.pathSeparator}rules.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(rules));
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

    final url = urlMatch.group(1)!;
    final bool wantsKiosk = rest.contains('--kiosk');
    final browser = detectBrowser();

    if (browser.executable == null) {
      CastidoLogger.warn('No browser binary found for: $trimmed');
      return trimmed;
    }

    if (browser.isChromiumFamily) {
      final profileDir = resolveCastidoPath('kiosk_profile');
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

      if (adShield || shortsAutoScroll) {
        final extPath = syncExtensionFiles(
          adShield: adShield,
          shortsAutoScroll: shortsAutoScroll,
        );
        args.add('--load-extension="$extPath"');
      }

      args.add('"$url"');
      final cmdOut = args.join(' ');
      CastidoLogger.info('Kiosk launch (${browser.executable}, AdShield=$adShield, ShortsAuto=$shortsAutoScroll): $url');
      return cmdOut;
    } else {
      final cmdOut = '${browser.executable} ${wantsKiosk ? '--kiosk ' : ''}"$url"';
      CastidoLogger.info('Kiosk fallback (${browser.executable}): $url');
      return cmdOut;
    }
  }
}
