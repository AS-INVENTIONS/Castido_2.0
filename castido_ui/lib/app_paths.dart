import 'dart:io';

String getCastidoBaseDir() {
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  if (File('$exeDir${Platform.pathSeparator}theme.json').existsSync() ||
      Directory('$exeDir${Platform.pathSeparator}themes').existsSync()) {
    return exeDir;
  }
  return Directory.current.path;
}

String resolveCastidoPath(String relative) {
  if (relative.startsWith('/')) return relative;
  return '${getCastidoBaseDir()}${Platform.pathSeparator}$relative';
}
