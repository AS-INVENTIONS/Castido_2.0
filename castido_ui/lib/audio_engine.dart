import 'package:media_kit/media_kit.dart';
import 'castido_logger.dart';

class CastidoAudioEngine {
  Player? _startupPlayer;
  Player? _bgPlayer;

  bool isMuted = false;
  String _currentBgSource = '';
  double _currentBgVolume = 0.4;
  bool _currentBgLoop = true;
  bool _pausedForApp = false;

  void _ensurePlayers() {
    _startupPlayer ??= Player();
    _bgPlayer ??= Player();
  }

  Future<void> playStartupSound(String source, {double volume = 0.7}) async {
    if (source.trim().isEmpty || isMuted) return;
    try {
      _ensurePlayers();
      await _startupPlayer!.setPlaylistMode(PlaylistMode.none);
      await _startupPlayer!.setVolume((volume * 100.0).clamp(0.0, 100.0));
      await _startupPlayer!.open(Media(source), play: true);
      CastidoLogger.info('Startup Sound: $source');
    } catch (e) {
      CastidoLogger.warn('Startup sound error: $e');
    }
  }

  Future<void> stopStartupSound() async {
    try {
      await _startupPlayer?.stop();
    } catch (_) {}
  }

  Future<void> setBgAudio(String source, {double volume = 0.4, bool loop = true}) async {
    _currentBgSource = source.trim();
    _currentBgVolume = volume;
    _currentBgLoop = loop;
    _pausedForApp = false;

    if (_currentBgSource.isEmpty) {
      await stopBgAudio();
      return;
    }

    try {
      _ensurePlayers();
      await _bgPlayer!.setPlaylistMode(loop ? PlaylistMode.single : PlaylistMode.none);
      await _bgPlayer!.setVolume(isMuted ? 0.0 : (volume * 100.0).clamp(0.0, 100.0));
      await _bgPlayer!.open(Media(_currentBgSource), play: !isMuted);
      CastidoLogger.info('BG Audio: $_currentBgSource (muted=$isMuted)');
    } catch (e) {
      CastidoLogger.warn('BG audio error: $e');
    }
  }

  Future<void> stopBgAudio() async {
    _currentBgSource = '';
    try {
      await _bgPlayer?.stop();
    } catch (_) {}
  }

  Future<void> setMuted(bool muted) async {
    isMuted = muted;
    try {
      if (muted) {
        await _startupPlayer?.stop();
        await _bgPlayer?.setVolume(0.0);
        await _bgPlayer?.pause();
      } else if (_currentBgSource.isNotEmpty && !_pausedForApp) {
        await _bgPlayer?.setVolume((_currentBgVolume * 100.0).clamp(0.0, 100.0));
        await _bgPlayer?.play();
      }
    } catch (_) {}
  }

  Future<void> pauseForAppLaunch() async {
    _pausedForApp = true;
    try {
      await _startupPlayer?.stop();
      await _bgPlayer?.pause();
    } catch (_) {}
  }

  Future<void> resumeAfterApp() async {
    if (!_pausedForApp) return;
    _pausedForApp = false;
    try {
      if (!isMuted && _currentBgSource.isNotEmpty) {
        await _bgPlayer?.setPlaylistMode(_currentBgLoop ? PlaylistMode.single : PlaylistMode.none);
        await _bgPlayer?.setVolume((_currentBgVolume * 100.0).clamp(0.0, 100.0));
        await _bgPlayer?.play();
      }
    } catch (_) {}
  }

  void dispose() {
    try {
      _startupPlayer?.dispose();
      _bgPlayer?.dispose();
    } catch (_) {}
  }
}
