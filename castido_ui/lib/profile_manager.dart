import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cryptography/cryptography.dart';

import 'app_paths.dart';
import 'castido_logger.dart';

class PairedDevice {
  final String deviceId;
  final String deviceName;
  final String publicKeyBase64;
  final String pairedAt;
  String lastSeen;

  PairedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.publicKeyBase64,
    required this.pairedAt,
    required this.lastSeen,
  });

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'publicKeyBase64': publicKeyBase64,
        'pairedAt': pairedAt,
        'lastSeen': lastSeen,
      };

  factory PairedDevice.fromJson(Map<String, dynamic> j) => PairedDevice(
        deviceId: (j['deviceId'] ?? '').toString(),
        deviceName: (j['deviceName'] ?? 'Unknown Device').toString(),
        publicKeyBase64: (j['publicKeyBase64'] ?? '').toString(),
        pairedAt: (j['pairedAt'] ?? '').toString(),
        lastSeen: (j['lastSeen'] ?? '').toString(),
      );
}

class ActivePairingWindow {
  final String code;
  final String secretBase64;
  final DateTime expiresAt;

  ActivePairingWindow({
    required this.code,
    required this.secretBase64,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
  int get remainingSeconds => math.max(0, expiresAt.difference(DateTime.now()).inSeconds);
}

class _ChallengeNonce {
  final String nonce;
  final DateTime expiresAt;
  _ChallengeNonce(this.nonce, this.expiresAt);
}

class CastidoProfileManager {
  String tvId = '';
  String adminPasswordHash = '';
  String adminPasswordSalt = '';
  bool lockConsoleWithPassword = false;
  bool allowLegacyDevToken = true;

  List<PairedDevice> pairedDevices = [];
  ActivePairingWindow? activePairing;

  final Map<String, String> _activeSessions = {}; // deviceId -> sessionToken
  final Map<String, _ChallengeNonce> _pendingNonces = {}; // deviceId -> nonce

  final _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 50000,
    bits: 256,
  );
  final _ed25519 = Ed25519();
  final _hmacSha256 = Hmac.sha256();

  File get _profileFile => File(resolveCastidoPath('profile_config.json'));
  File get _devicesFile => File(resolveCastidoPath('paired_devices.json'));

  static String _randomChars(int len) {
    final rnd = math.Random.secure();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(len, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  static List<int> _randomBytes(int len) {
    final rnd = math.Random.secure();
    return List<int>.generate(len, (_) => rnd.nextInt(256));
  }

  bool get hasAdminPassword => adminPasswordHash.isNotEmpty && adminPasswordSalt.isNotEmpty;

  Future<void> init() async {
    try {
      if (await _profileFile.exists()) {
        final raw = jsonDecode(await _profileFile.readAsString());
        if (raw is Map<String, dynamic>) {
          tvId = (raw['tvId'] ?? '').toString();
          adminPasswordHash = (raw['adminPasswordHash'] ?? '').toString();
          adminPasswordSalt = (raw['adminPasswordSalt'] ?? '').toString();
          lockConsoleWithPassword = raw['lockConsoleWithPassword'] == true;
          allowLegacyDevToken = raw['allowLegacyDevToken'] != false;
        }
      }
      if (tvId.isEmpty) {
        tvId = 'CASTIDO-${_randomChars(6)}';
        await _saveProfile();
      }
      if (await _devicesFile.exists()) {
        final rawList = jsonDecode(await _devicesFile.readAsString());
        if (rawList is List) {
          pairedDevices = rawList
              .whereType<Map>()
              .map((m) => PairedDevice.fromJson(Map<String, dynamic>.from(m)))
              .where((d) => d.deviceId.isNotEmpty && d.publicKeyBase64.isNotEmpty)
              .toList();
        }
      }
    } catch (e) {
      CastidoLogger.warn('Profile init fallback: $e');
    }
  }

  Future<void> _saveProfile() async {
    try {
      await _profileFile.writeAsString(jsonEncode({
        'tvId': tvId,
        'adminPasswordHash': adminPasswordHash,
        'adminPasswordSalt': adminPasswordSalt,
        'lockConsoleWithPassword': lockConsoleWithPassword,
        'allowLegacyDevToken': allowLegacyDevToken,
      }));
    } catch (_) {}
  }

  Future<void> _saveDevices() async {
    try {
      await _devicesFile.writeAsString(jsonEncode(pairedDevices.map((d) => d.toJson()).toList()));
    } catch (_) {}
  }

  Future<String> _deriveHash(String password, List<int> salt) async {
    final key = await _pbkdf2.deriveKeyFromPassword(password: password, nonce: salt);
    final bytes = await key.extractBytes();
    return base64Encode(bytes);
  }

  Future<void> setAdminPassword(String password) async {
    if (password.isEmpty) {
      adminPasswordHash = '';
      adminPasswordSalt = '';
      lockConsoleWithPassword = false;
    } else {
      final salt = _randomBytes(16);
      adminPasswordSalt = base64Encode(salt);
      adminPasswordHash = await _deriveHash(password, salt);
    }
    await _saveProfile();
    CastidoLogger.info(password.isEmpty ? 'Admin Password cleared' : 'Admin Password updated (PBKDF2)');
  }

  Future<bool> verifyAdminPassword(String password) async {
    if (!hasAdminPassword) return false;
    try {
      final salt = base64Decode(adminPasswordSalt);
      final h = await _deriveHash(password, salt);
      return _constantTimeEq(h, adminPasswordHash);
    } catch (_) {
      return false;
    }
  }

  Future<void> setConsoleLock(bool locked) async {
    lockConsoleWithPassword = locked && hasAdminPassword;
    await _saveProfile();
  }

  Future<void> setAllowLegacyDevToken(bool allow) async {
    allowLegacyDevToken = allow;
    await _saveProfile();
  }

  bool _constantTimeEq(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  ActivePairingWindow startPairingWindow() {
    final code = _randomChars(8);
    final secret = base64Encode(_randomBytes(32));
    activePairing = ActivePairingWindow(
      code: code,
      secretBase64: secret,
      expiresAt: DateTime.now().add(const Duration(seconds: 120)),
    );
    final maskedCode = code.length > 3 ? '${code.substring(0, 3)}*****' : '***';
    CastidoLogger.info('Crypto Pairing Window started (120s, code=$maskedCode)');
    return activePairing!;
  }

  void cancelPairingWindow() {
    activePairing = null;
  }

  String buildPairingQrPayload(String ip, int port) {
    final w = activePairing;
    if (w == null || w.isExpired) return '';
    return 'castido://pair?ip=$ip&port=$port&tvId=$tvId&code=${w.code}&secret=${Uri.encodeComponent(w.secretBase64)}&pwReq=$hasAdminPassword';
  }

  Future<Map<String, dynamic>> handlePairRequest({
    required String deviceId,
    required String deviceName,
    required String publicKeyBase64,
    required String pairingCode,
    required String handshakeProofBase64,
    String adminPassword = '',
  }) async {
    final w = activePairing;
    if (w == null || w.isExpired) {
      activePairing = null;
      return {'ok': false, 'error': 'Pairing window expired or not active'};
    }
    if (!_constantTimeEq(pairingCode.trim(), w.code)) {
      return {'ok': false, 'error': 'Invalid pairing code'};
    }
    if (deviceId.trim().isEmpty || publicKeyBase64.trim().isEmpty) {
      return {'ok': false, 'error': 'Missing deviceId or publicKey'};
    }

    // Verify public key is valid 32-byte Ed25519 key
    List<int> pubBytes;
    try {
      pubBytes = base64Decode(publicKeyBase64.trim());
      if (pubBytes.length != 32) {
        return {'ok': false, 'error': 'Invalid Ed25519 public key length'};
      }
    } catch (_) {
      return {'ok': false, 'error': 'Invalid base64 public key'};
    }

    // Verify HMAC-SHA256(pairingSecret, "$deviceId|$publicKeyBase64|$pairingCode")
    try {
      final secretBytes = base64Decode(w.secretBase64);
      final mac = await _hmacSha256.calculateMac(
        utf8.encode('${deviceId.trim()}|${publicKeyBase64.trim()}|${w.code}'),
        secretKey: SecretKey(secretBytes),
      );
      final expectedProof = base64Encode(mac.bytes);
      if (!_constantTimeEq(handshakeProofBase64.trim(), expectedProof)) {
        return {'ok': false, 'error': 'Cryptographic handshake proof failed'};
      }
    } catch (_) {
      return {'ok': false, 'error': 'Handshake verification error'};
    }

    if (hasAdminPassword) {
      final pwOk = await verifyAdminPassword(adminPassword);
      if (!pwOk) {
        return {'ok': false, 'error': 'Incorrect TV Admin Password'};
      }
    }

    // Single-use pairing window consumed immediately!
    activePairing = null;

    final nowStr = DateTime.now().toIso8601String().substring(0, 19).replaceFirst('T', ' ');
    pairedDevices.removeWhere((d) => d.deviceId == deviceId.trim());
    pairedDevices.add(PairedDevice(
      deviceId: deviceId.trim(),
      deviceName: deviceName.trim().isEmpty ? 'Castido Mobile' : deviceName.trim(),
      publicKeyBase64: publicKeyBase64.trim(),
      pairedAt: nowStr,
      lastSeen: nowStr,
    ));
    await _saveDevices();

    final sess = base64Encode(_randomBytes(24));
    _activeSessions[deviceId.trim()] = sess;
    CastidoLogger.success('Paired Mobile Device via Ed25519: $deviceName ($deviceId)');
    return {
      'ok': true,
      'tvId': tvId,
      'sessionToken': sess,
    };
  }

  String? issueChallenge(String deviceId) {
    final exists = pairedDevices.any((d) => d.deviceId == deviceId.trim());
    if (!exists) return null;
    final nonce = base64Encode(_randomBytes(32));
    _pendingNonces[deviceId.trim()] = _ChallengeNonce(
      nonce,
      DateTime.now().add(const Duration(seconds: 30)),
    );
    return nonce;
  }

  Future<Map<String, dynamic>> verifyChallenge({
    required String deviceId,
    required String nonce,
    required String signatureBase64,
  }) async {
    final id = deviceId.trim();
    final pending = _pendingNonces[id];
    _pendingNonces.remove(id);
    if (pending == null || DateTime.now().isAfter(pending.expiresAt) || !_constantTimeEq(nonce, pending.nonce)) {
      return {'ok': false, 'error': 'Challenge expired or invalid'};
    }

    final dev = pairedDevices.cast<PairedDevice?>().firstWhere(
          (d) => d?.deviceId == id,
          orElse: () => null,
        );
    if (dev == null) {
      return {'ok': false, 'error': 'Device not paired'};
    }

    try {
      final pubBytes = base64Decode(dev.publicKeyBase64);
      final sigBytes = base64Decode(signatureBase64.trim());
      final ok = await _ed25519.verify(
        utf8.encode(nonce),
        signature: Signature(
          sigBytes,
          publicKey: SimplePublicKey(pubBytes, type: KeyPairType.ed25519),
        ),
      );
      if (!ok) {
        return {'ok': false, 'error': 'Ed25519 signature invalid'};
      }
    } catch (_) {
      return {'ok': false, 'error': 'Signature verification error'};
    }

    dev.lastSeen = DateTime.now().toIso8601String().substring(0, 19).replaceFirst('T', ' ');
    await _saveDevices();

    final sess = base64Encode(_randomBytes(24));
    _activeSessions[id] = sess;
    CastidoLogger.info('Crypto Session Verified: ${dev.deviceName}');
    return {'ok': true, 'tvId': tvId, 'sessionToken': sess};
  }

  bool isDeviceSessionValid(String? deviceId, String? sessionToken) {
    if (deviceId == null || sessionToken == null) return false;
    final id = deviceId.trim();
    if (!pairedDevices.any((d) => d.deviceId == id)) return false;
    final expected = _activeSessions[id];
    if (expected == null) return false;
    return _constantTimeEq(expected, sessionToken.trim());
  }

  Future<bool> revokeDevice(String deviceId) async {
    final before = pairedDevices.length;
    pairedDevices.removeWhere((d) => d.deviceId == deviceId);
    _activeSessions.remove(deviceId);
    _pendingNonces.remove(deviceId);
    if (pairedDevices.length != before) {
      await _saveDevices();
      CastidoLogger.warn('Revoked Device Access: $deviceId');
      return true;
    }
    return false;
  }

  Future<void> revokeAllDevices() async {
    pairedDevices.clear();
    _activeSessions.clear();
    _pendingNonces.clear();
    await _saveDevices();
    CastidoLogger.warn('All Paired Mobile Devices Logged Out & Revoked');
  }
}
