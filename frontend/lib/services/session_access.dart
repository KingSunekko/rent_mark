/// Shared transports resolve the latest token only within the originating
/// session. A request from an old account must never run as a new account.
class SessionAccess {
  static Future<String> Function(String token, {bool forceRefresh})? resolve;

  static Future<String> token(String original, {bool forceRefresh = false}) =>
      resolve?.call(original, forceRefresh: forceRefresh) ??
      Future.value(original);
}
