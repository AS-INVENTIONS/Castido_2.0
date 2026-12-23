import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'guest_manager.dart';
import 'profile_manager.dart';

class CastidoGuestQrDrawer extends StatefulWidget {
  final CastidoGuestManager guestManager;
  final String serverIp;
  final int serverPort;
  final Color accentColor;
  final VoidCallback onGuestChanged;
  final VoidCallback onShowFullTvQr;

  const CastidoGuestQrDrawer({
    super.key,
    required this.guestManager,
    required this.serverIp,
    required this.serverPort,
    required this.accentColor,
    required this.onGuestChanged,
    required this.onShowFullTvQr,
  });

  @override
  State<CastidoGuestQrDrawer> createState() => _CastidoGuestQrDrawerState();
}

class _CastidoGuestQrDrawerState extends State<CastidoGuestQrDrawer> {
  bool _open = false;
  int _qrMode = 0; // 0 = Remote QR, 1 = Wi-Fi QR
  late final TextEditingController _ssidCtrl;
  late final TextEditingController _passCtrl;

  @override
  void initState() {
    super.initState();
    _ssidCtrl = TextEditingController(text: widget.guestManager.config.wifiSsid);
    _passCtrl = TextEditingController(text: widget.guestManager.config.wifiPassword);
  }

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.guestManager.config;
    final remoteUrl = widget.guestManager.buildGuestRemoteUrl(widget.serverIp, widget.serverPort);
    final wifiQr = widget.guestManager.buildWifiQrPayload();

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF10182B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _open ? widget.accentColor.withOpacity(0.65) : Colors.white12,
          width: _open ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        children: [
          // Top Slider Handle (1-Click Open / 1-Click Close)
          InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, color: widget.accentColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _open ? 'QR CONNECTION DRAWER (Click to Close)' : 'OPEN CONNECTION QR SLIDER',
                          style: TextStyle(color: widget.accentColor, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1.0),
                        ),
                        Text(
                          'Token: ${cfg.guestToken}  •  Tap to slide ${_open ? "up" : "down"} QR & Wi-Fi',
                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 240),
                    child: Icon(Icons.keyboard_arrow_down_rounded, color: widget.accentColor, size: 26),
                  ),
                ],
              ),
            ),
          ),

          // Smooth Pull-Down Content
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: !_open
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      children: [
                        const Divider(color: Colors.white10, height: 12),
                        const SizedBox(height: 8),
                        // Segmented Pill Switch: Remote QR | Wi-Fi QR
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF070C17),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _pillOption(0, Icons.phonelink_rounded, 'Connection QR'),
                              _pillOption(1, Icons.wifi_rounded, 'Wi-Fi Join QR'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Tap QR card to flip smoothly between Connection QR <-> Wi-Fi QR
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          child: _qrMode == 0
                              ? Column(
                                  key: const ValueKey('qr_remote'),
                                  children: [
                                    GestureDetector(
                                      onTap: () => setState(() => _qrMode = 1),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: QrImageView(
                                          data: remoteUrl,
                                          version: QrVersions.auto,
                                          size: 165,
                                          backgroundColor: Colors.white,
                                          padding: const EdgeInsets.all(10),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SelectableText(
                                      remoteUrl,
                                      style: const TextStyle(color: Colors.white60, fontSize: 11, fontFamily: 'monospace'),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Tap QR to switch to Wi-Fi QR',
                                      style: TextStyle(color: Colors.white38, fontSize: 10),
                                    ),
                                  ],
                                )
                              : Column(
                                  key: const ValueKey('qr_wifi'),
                                  children: [
                                    if (wifiQr.isNotEmpty)
                                      GestureDetector(
                                        onTap: () => setState(() => _qrMode = 0),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(14),
                                          child: QrImageView(
                                            data: wifiQr,
                                            version: QrVersions.auto,
                                            size: 165,
                                            backgroundColor: Colors.white,
                                            padding: const EdgeInsets.all(10),
                                          ),
                                        ),
                                      )
                                    else
                                      const Padding(
                                        padding: EdgeInsets.symmetric(vertical: 20),
                                        child: Text('Enter Wi-Fi SSID below to generate Wi-Fi QR', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                      ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _ssidCtrl,
                                            style: const TextStyle(color: Colors.white, fontSize: 12),
                                            decoration: const InputDecoration(
                                              labelText: 'Wi-Fi SSID',
                                              labelStyle: TextStyle(color: Colors.white54, fontSize: 11),
                                              isDense: true,
                                              filled: true,
                                              fillColor: Color(0xFF070C17),
                                              border: OutlineInputBorder(borderSide: BorderSide.none),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _passCtrl,
                                            obscureText: true,
                                            style: const TextStyle(color: Colors.white, fontSize: 12),
                                            decoration: const InputDecoration(
                                              labelText: 'Wi-Fi Password',
                                              labelStyle: TextStyle(color: Colors.white54, fontSize: 11),
                                              isDense: true,
                                              filled: true,
                                              fillColor: Color(0xFF070C17),
                                              border: OutlineInputBorder(borderSide: BorderSide.none),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: widget.accentColor,
                                            foregroundColor: Colors.black,
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                          ),
                                          onPressed: () async {
                                            await widget.guestManager.updateWifiInfo(_ssidCtrl.text, _passCtrl.text);
                                            setState(() {});
                                            widget.onGuestChanged();
                                          },
                                          child: const Text('Save', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                        ),

                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.orangeAccent,
                                side: const BorderSide(color: Colors.orangeAccent),
                              ),
                              onPressed: () async {
                                await widget.guestManager.rotateToken();
                                setState(() {});
                                widget.onGuestChanged();
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Kick & Rotate QR', style: TextStyle(fontSize: 11)),
                            ),
                            const SizedBox(width: 10),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: widget.accentColor,
                                foregroundColor: Colors.black,
                              ),
                              onPressed: widget.onShowFullTvQr,
                              icon: const Icon(Icons.tv_rounded, size: 16),
                              label: const Text('Show Full-TV QR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _pillOption(int idx, IconData icon, String label) {
    final active = _qrMode == idx;
    return GestureDetector(
      onTap: () => setState(() => _qrMode = idx),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? widget.accentColor : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: active ? Colors.black : Colors.white60),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CastidoTvQrShowcase extends StatefulWidget {
  final bool isPairing;
  final CastidoGuestManager guestManager;
  final CastidoProfileManager profileManager;
  final String serverIp;
  final int serverPort;
  final Color accentColor;
  final bool readOnlyGuest;
  final VoidCallback onRotateGuestToken;
  final VoidCallback onClose;

  const CastidoTvQrShowcase({
    super.key,
    required this.isPairing,
    required this.guestManager,
    required this.profileManager,
    required this.serverIp,
    required this.serverPort,
    required this.accentColor,
    this.readOnlyGuest = false,
    required this.onRotateGuestToken,
    required this.onClose,
  });

  @override
  State<CastidoTvQrShowcase> createState() => _CastidoTvQrShowcaseState();
}

class _CastidoTvQrShowcaseState extends State<CastidoTvQrShowcase> {
  int _guestTab = 0; // 0 = Remote QR, 1 = Wi-Fi QR (with side-by-side option or clean flip)

  Widget _qrBox(String data, double size, Color glow) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF070D19),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: glow.withOpacity(0.65), width: 2.0),
        boxShadow: [BoxShadow(color: glow.withOpacity(0.24), blurRadius: 28, spreadRadius: 2)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: QrImageView(
          data: data,
          version: QrVersions.auto,
          size: size,
          backgroundColor: Colors.white,
          padding: const EdgeInsets.all(12),
        ),
      ),
    );
  }

  Widget _permChip(String label, bool ok) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ok ? widget.accentColor.withOpacity(0.14) : Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ok ? widget.accentColor.withOpacity(0.6) : Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.lock_rounded, size: 13, color: ok ? widget.accentColor : Colors.white38),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(color: ok ? Colors.white : Colors.white38, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isPairing) {
      final pairing = widget.profileManager.activePairing;
      final valid = pairing != null && !pairing.isExpired;
      final payload = valid ? widget.profileManager.buildPairingQrPayload(widget.serverIp, widget.serverPort) : '';
      return Container(
        color: Colors.black.withOpacity(0.82),
        child: Center(
          child: Container(
            width: 540,
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF0C1528), Color(0xFF050914)]),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: widget.accentColor.withOpacity(0.65), width: 2.0),
              boxShadow: [BoxShadow(color: widget.accentColor.withOpacity(0.25), blurRadius: 50)],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.verified_user_rounded, color: widget.accentColor, size: 36),
                const SizedBox(height: 10),
                const Text('CRYPTO DEVICE PAIRING', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.8)),
                const SizedBox(height: 4),
                Text('${widget.profileManager.tvId}  •  Ed25519 Zero-Trust Handshake', style: TextStyle(color: widget.accentColor, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 22),
                if (valid && payload.isNotEmpty) ...[
                  _qrBox(payload, 240, widget.accentColor),
                  const SizedBox(height: 16),
                  Text('Code: ${pairing.code}   •   Expires in ${pairing.remainingSeconds}s', style: const TextStyle(color: Colors.amber, fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.bold)),
                ] else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Text('Pairing window expired or completed!', style: TextStyle(color: Colors.white70, fontSize: 15)),
                  ),
                const SizedBox(height: 20),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13)),
                  onPressed: widget.onClose,
                  child: const Text('Close (Esc)', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final cfg = widget.guestManager.config;
    final remoteUrl = widget.guestManager.buildGuestRemoteUrl(widget.serverIp, widget.serverPort);
    final wifiQr = widget.guestManager.buildWifiQrPayload();

    return Container(
      color: Colors.black.withOpacity(0.82),
      child: Center(
        child: Container(
          width: 600,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF0B1325), Color(0xFF050914)]),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: widget.accentColor.withOpacity(0.6), width: 1.8),
            boxShadow: [BoxShadow(color: widget.accentColor.withOpacity(0.22), blurRadius: 50)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.qr_code_scanner_rounded, color: widget.accentColor, size: 28),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('CASTIDO GUEST CONNECT', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.6)),
                          Text('${widget.serverIp}:${widget.serverPort}', style: TextStyle(color: widget.accentColor, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF38EF7D).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFF38EF7D)),
                    ),
                    child: Text('TOKEN: ${cfg.guestToken}', style: const TextStyle(color: Color(0xFF38EF7D), fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (wifiQr.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0xFF070C17), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white12)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () => setState(() => _guestTab = 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(color: _guestTab == 0 ? widget.accentColor : Colors.transparent, borderRadius: BorderRadius.circular(999)),
                          child: Text('Connection QR', style: TextStyle(color: _guestTab == 0 ? Colors.black : Colors.white70, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _guestTab = 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(color: _guestTab == 1 ? widget.accentColor : Colors.transparent, borderRadius: BorderRadius.circular(999)),
                          child: Text('Wi-Fi Join QR', style: TextStyle(color: _guestTab == 1 ? Colors.black : Colors.white70, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: _guestTab == 0 || wifiQr.isEmpty
                    ? Column(
                        key: const ValueKey('tv_remote'),
                        children: [
                          GestureDetector(
                            onTap: wifiQr.isNotEmpty ? () => setState(() => _guestTab = 1) : null,
                            child: _qrBox(remoteUrl, 235, widget.accentColor),
                          ),
                          const SizedBox(height: 10),
                          const Text('Scan with Phone Camera to Open Remote', style: TextStyle(color: Colors.white70, fontSize: 13)),
                        ],
                      )
                    : Column(
                        key: const ValueKey('tv_wifi'),
                        children: [
                          GestureDetector(
                            onTap: () => setState(() => _guestTab = 0),
                            child: _qrBox(wifiQr, 235, Colors.white70),
                          ),
                          const SizedBox(height: 10),
                          Text('Join Wi-Fi: ${cfg.wifiSsid}  (Tap QR to return)', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                        ],
                      ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _permChip('D-Pad', cfg.allowDpad),
                  _permChip('Keyboard', cfg.allowKeyboard),
                  _permChip('Audio', cfg.allowVolume),
                  _permChip('Themes', cfg.allowThemes),
                  _permChip('Wallpaper', cfg.allowWallpaper),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!widget.readOnlyGuest) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.orangeAccent, side: const BorderSide(color: Colors.orangeAccent)),
                      onPressed: widget.onRotateGuestToken,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Kick & Rotate QR'),
                    ),
                    const SizedBox(width: 14),
                  ],
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12)),
                    onPressed: widget.onClose,
                    child: const Text('Close (Esc / G)', style: TextStyle(fontWeight: FontWeight.w900)),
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
