import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:url_launcher/url_launcher.dart';
import '../config/api_config.dart';
import '../config/external_auth_redirect.dart';
import 'api_client.dart';

/// The ways to log in that the backend offers (GET /api/auth/config).
class LoginOptions {
  final bool localLoginEnabled;
  final ExternalAuthServer? external;

  const LoginOptions({required this.localLoginEnabled, this.external});

  /// Used until the backend answers, and when it cannot (older backend, offline).
  static const passwordOnly = LoginOptions(localLoginEnabled: true);

  factory LoginOptions.fromJson(Map<String, dynamic> json) {
    final external = json['external'] as Map<String, dynamic>?;
    return LoginOptions(
      localLoginEnabled: json['localLoginEnabled'] as bool,
      external: external == null ? null : ExternalAuthServer.fromJson(external),
    );
  }
}

class ExternalAuthServer {
  final String issuer;
  final String clientId;

  /// RFC 8707 resource: makes the auth server issue tokens meant for Tracko.
  final String resource;
  final List<String> scopes;

  ExternalAuthServer.fromJson(Map<String, dynamic> json)
      : issuer = json['issuer'] as String,
        clientId = json['clientId'] as String,
        resource = json['resource'] as String,
        scopes = List<String>.from(json['scopes'] as List);
}

/// A failed login or refresh. [message] can be shown to the user.
class ExternalAuthException implements Exception {
  final String message;

  const ExternalAuthException(this.message);

  @override
  String toString() => message;
}

/// Login through the owner's OAuth 2.1 / OIDC server: authorization code with
/// PKCE in the system browser, as a public client.
///
/// This class keeps the refresh token. The access token goes where a password
/// login puts Tracko's own token, so the rest of the app sees no difference.
///
/// Exceptions from the oauth2 and http packages can contain tokens. Do not log
/// them or show them.
class ExternalAuthService {
  static const _sessionKey = 'external_auth_session';
  static const _timeout = Duration(seconds: 25);
  static const _unreachable = ExternalAuthException(
      'Could not reach the sign-in server. Please try again.');
  static const _failed =
      ExternalAuthException('Sign-in failed. Please try again.');

  final ApiClient _api;
  final _http = http.Client();
  final _storage = const FlutterSecureStorage();
  final _endpoints = <String, _Endpoints>{};

  _Session? _session;

  /// Changes on every login and logout, so that a reply to an older request
  /// cannot bring back a session that has ended.
  int _generation = 0;

  Uri? _openLoginPage;

  ExternalAuthService({required ApiClient api}) : _api = api;

  Future<LoginOptions> loadOptions() async {
    try {
      final options = LoginOptions.fromJson(
          await _api.get<Map<String, dynamic>>(ApiConfig.authConfig));
      final server = options.external;
      // Browsers only allow a new window right after a click, so there must be
      // no request left to wait for by then.
      if (server != null) _discover(server.issuer).ignore();
      return options;
    } catch (_) {
      return LoginOptions.passwordOnly;
    }
  }

  /// Returns an access token, or null when the user cancelled. Calls [onReturn]
  /// when the user is back from the login page and the rest happens by itself.
  Future<String?> signIn(ExternalAuthServer server,
      {void Function()? onReturn}) async {
    final generation = _generation;
    try {
      final endpoints = await _discover(server.issuer);
      final grant = oauth2.AuthorizationCodeGrant(
        server.clientId,
        endpoints.authorization,
        endpoints.token,
        basicAuth: false,
        httpClient: _http,
      );
      final url = grant.getAuthorizationUrl(
        ExternalAuthRedirect.redirectUri,
        scopes: server.scopes,
        state: _randomState(),
      );

      final callback = await _openBrowser(url.replace(queryParameters: {
        ...url.queryParameters,
        'resource': server.resource,
      }));
      if (callback == null || generation != _generation) return null;
      onReturn?.call();

      // Checks state, then exchanges the code.
      final client = await grant
          .handleAuthorizationResponse(callback.queryParameters)
          .timeout(_timeout);
      if (generation != _generation) return null;

      await clear();
      final refreshToken = client.credentials.refreshToken;
      if (refreshToken != null) {
        await _saveSession(_Session(
          refreshToken: refreshToken,
          tokenEndpoint: endpoints.token,
          clientId: server.clientId,
          resource: server.resource,
        ));
      }
      return client.credentials.accessToken;
    } on oauth2.AuthorizationException catch (e) {
      switch (e.error) {
        case 'access_denied':
          throw const ExternalAuthException('Sign-in was declined.');
        case 'invalid_request':
          throw const ExternalAuthException(
              'Your account does not have access to this app.');
        default:
          throw _failed;
      }
    } on FormatException {
      throw _failed;
    } on TimeoutException {
      throw _unreachable;
    } on http.ClientException {
      throw _unreachable;
    }
  }

  /// Opens the login page of the running [signIn] again. On web nothing reports
  /// that the user closed it.
  Future<void> reopenBrowser() async {
    final url = _openLoginPage;
    if (url != null) await launchUrl(url);
  }

  Future<bool> hasSession() async {
    try {
      return await _loadSession() != null;
    } catch (_) {
      return false;
    }
  }

  /// Returns a new access token, or null when the auth server no longer accepts
  /// the refresh token.
  ///
  /// Throws on everything else, such as no network, 429 or 5xx: the session may
  /// still be good then. Never call this twice at the same time, because the
  /// auth server ends the session when a refresh token is used again.
  ///
  /// Not done with the oauth2 package, which cannot send `resource` here.
  /// Without it the new token would no longer be meant for Tracko.
  Future<String?> refresh() async {
    final generation = _generation;
    final session = await _loadSession();
    if (session == null) return null;

    final response = await _http.post(session.tokenEndpoint, body: {
      'grant_type': 'refresh_token',
      'refresh_token': session.refreshToken,
      'client_id': session.clientId,
      'resource': session.resource,
    }).timeout(_timeout);
    final body = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      if (body['error'] == 'invalid_grant') return null;
      throw _unreachable;
    }
    if (generation != _generation) throw _failed;

    await _saveSession(
        session.withRefreshToken(body['refresh_token'] as String?));
    return body['access_token'] as String;
  }

  /// Logs out: ends the login on the auth server, then forgets it here. When the
  /// auth server does not answer, only the second part happens.
  Future<void> signOut() async {
    try {
      await _endLoginOnServer().timeout(const Duration(seconds: 5));
    } catch (_) {
      // The refresh token stays valid there until it expires.
    }
    await clear();
  }

  /// Revokes the refresh token, and with it every older one of this login.
  Future<void> _endLoginOnServer() async {
    // The auth server asks for a valid access token here, and the current one
    // may have expired.
    final accessToken = await refresh();
    final session = _session;
    if (accessToken == null || session == null) return;
    await _http.post(
      session.tokenEndpoint.resolve('revoke'),
      headers: {'Authorization': 'Bearer $accessToken'},
      body: {'token': session.refreshToken},
    );
  }

  Future<void> clear() async {
    _generation++;
    _session = null;
    if (!kIsWeb) await _storage.delete(key: _sessionKey);
  }

  Future<_Session?> _loadSession() async {
    if (_session != null || kIsWeb) return _session;
    final stored = await _storage.read(key: _sessionKey);
    return stored == null
        ? null
        : _Session.fromJson(jsonDecode(stored) as Map<String, dynamic>);
  }

  /// On web the session stays in memory, because any script on the page can
  /// read the browser's storage. After a reload the user logs in again once the
  /// access token has expired.
  Future<void> _saveSession(_Session session) async {
    _session = session;
    if (kIsWeb) return;
    await _storage.write(
        key: _sessionKey, value: jsonEncode(session.toJson()));
  }

  Future<_Endpoints> _discover(String issuer) async {
    final known = _endpoints[issuer];
    if (known != null) return known;

    final base = issuer.endsWith('/')
        ? issuer.substring(0, issuer.length - 1)
        : issuer;
    final response = await _http
        .get(Uri.parse('$base/.well-known/openid-configuration'))
        .timeout(_timeout);
    if (response.statusCode != 200) throw _unreachable;

    final document = jsonDecode(response.body) as Map<String, dynamic>;
    if (document['issuer'] != issuer) {
      throw const ExternalAuthException(
          'The sign-in server is not set up correctly.');
    }
    return _endpoints[issuer] = _Endpoints(
      authorization: Uri.parse(document['authorization_endpoint'] as String),
      token: Uri.parse(document['token_endpoint'] as String),
    );
  }

  Future<Uri?> _openBrowser(Uri url) async {
    _openLoginPage = url;
    try {
      return Uri.parse(await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: ExternalAuthRedirect.callbackUrlScheme,
        // Windows and Linux would otherwise use an embedded web view.
        options: const FlutterWebAuth2Options(useWebview: false),
      ));
    } on PlatformException catch (e) {
      // On web a closed login page ends as a timeout, with the code 'error'.
      if (e.code == 'CANCELED' || (kIsWeb && e.code == 'error')) return null;
      throw _failed;
    } finally {
      _openLoginPage = null;
    }
  }

  static String _randomState() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
  }
}

class _Endpoints {
  final Uri authorization;
  final Uri token;

  const _Endpoints({required this.authorization, required this.token});
}

/// What a refresh needs. It is stored together, so that a refresh token is only
/// ever sent to the auth server that issued it.
class _Session {
  final String refreshToken;
  final Uri tokenEndpoint;
  final String clientId;
  final String resource;

  const _Session({
    required this.refreshToken,
    required this.tokenEndpoint,
    required this.clientId,
    required this.resource,
  });

  _Session.fromJson(Map<String, dynamic> json)
      : refreshToken = json['refreshToken'] as String,
        tokenEndpoint = Uri.parse(json['tokenEndpoint'] as String),
        clientId = json['clientId'] as String,
        resource = json['resource'] as String;

  Map<String, dynamic> toJson() => {
        'refreshToken': refreshToken,
        'tokenEndpoint': tokenEndpoint.toString(),
        'clientId': clientId,
        'resource': resource,
      };

  /// The auth server may keep the old refresh token by not sending a new one.
  _Session withRefreshToken(String? rotated) => _Session(
        refreshToken: rotated ?? refreshToken,
        tokenEndpoint: tokenEndpoint,
        clientId: clientId,
        resource: resource,
      );
}
