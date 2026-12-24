class SecurityReport {
  final bool isSafe;
  final List<String> violations;

  SecurityReport({required this.isSafe, required this.violations});
}

class CastidoSecurityGuard {
  // Harmful system APIs & commands blocked in theme scripts
  static final List<RegExp> _blockedScriptPatterns = [
    RegExp(r'dart:io'),
    RegExp(r'dart:ffi'),
    RegExp(r'dart:isolate'),
    RegExp(r'\bProcess\b'),
    RegExp(r'\bFile\s*\('),
    RegExp(r'\bDirectory\s*\('),
    RegExp(r'\bSocket\b'),
    RegExp(r'\bHttpClient\b'),
    RegExp(r'\bInternetAddress\b'),
    RegExp(r'\bPlatform\.'),
    RegExp(r'\bexit\s*\('),
    RegExp(r'dart:mirrors'),
    RegExp(r'dart:js'),
    RegExp(r'dart:html'),
  ];

  // Destructive OS commands blocked at launcher bridge
  static final List<RegExp> _blockedShellPatterns = [
    RegExp(r'rm\s+-rf'),
    RegExp(r'rm\s+-[a-zA-Z]*[rf][a-zA-Z]*\s+/'),
    RegExp(r'\bchmod\s+777\b'),
    RegExp(r'\bmkfs\b'),
    RegExp(r'\bdd\s+if='),
    RegExp(r':\(\)\s*\{'),
    RegExp(r'>\s*/dev/sd'),
  ];

  static SecurityReport scanScript(String script) {
    final List<String> found = [];
    for (final pattern in _blockedScriptPatterns) {
      if (pattern.hasMatch(script)) {
        found.add('Blocked API detected: ${pattern.pattern}');
      }
    }
    return SecurityReport(isSafe: found.isEmpty, violations: found);
  }

  static bool isShellCommandSafe(String cmd) {
    for (final pattern in _blockedShellPatterns) {
      if (pattern.hasMatch(cmd)) return false;
    }
    return true;
  }
}
