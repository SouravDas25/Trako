import 'package:flutter/foundation.dart';

/// Where the auth server sends the browser back to after login.
///
/// Every value of [redirectUri] has to be registered for Tracko's client on the
/// auth server, which compares them exactly, port included. The native scheme
/// also appears in android/app/src/main/AndroidManifest.xml.
class ExternalAuthRedirect {
  /// Android, iOS and macOS: a private-use scheme (RFC 8252, section 7.1).
  static const String _nativeScheme = 'com.diwas.expensemanager';
  static const String _nativeUri = '$_nativeScheme:/oauth2redirect';

  /// Windows and Linux: a short-lived server on the loopback interface.
  static const String _desktopUri = 'http://127.0.0.1:43823/oauth2redirect';

  /// Web: web/auth.html on the origin that serves the app. In development that
  /// origin needs a fixed port: `flutter run -d chrome --web-port=5005`.
  static const String _webPage = 'auth.html';

  static bool get _isLoopback =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;

  static Uri get redirectUri {
    if (kIsWeb) return Uri.parse('${Uri.base.origin}/$_webPage');
    return Uri.parse(_isLoopback ? _desktopUri : _nativeUri);
  }

  /// What flutter_web_auth_2 waits for: a scheme, or the whole address on
  /// Windows and Linux.
  static String get callbackUrlScheme =>
      !kIsWeb && _isLoopback ? _desktopUri : redirectUri.scheme;
}
