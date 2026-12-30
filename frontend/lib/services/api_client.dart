import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../Utils/WidgetUtil.dart';
import '../Utils/AppLog.dart';
import 'SessionService.dart';
import 'external_auth_service.dart';
import 'package:tracko/di/di.dart';

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  late final Dio _dio;
  final _storage = const FlutterSecureStorage();
  static bool _isAutoSigningOut = false;
  static bool _suppressAuthHeader = false;

  static const _renewedFlag = 'tokenRenewed';
  static const _loginPaths = {ApiConfig.authLogin, ApiConfig.authLoginBasic};
  Future<bool>? _renewal;

  Future<String?> _readToken() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('jwt_token');
    }
    return _storage.read(key: 'jwt_token');
  }

  Future<void> _writeToken(String token) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('jwt_token', token);
      return;
    }
    await _storage.write(key: 'jwt_token', value: token);
  }

  /// Gets a new access token after a 401. Requests that fail together share one
  /// call, because the auth server accepts each refresh token only once.
  ///
  /// Returns whether to try the request again. Throws when the session may still
  /// be good but no new token could be fetched now.
  Future<bool> _renewToken(RequestOptions failed) =>
      _renewal ??= _doRenewToken(failed).whenComplete(() {
        _renewal = null;
      });

  Future<bool> _doRenewToken(RequestOptions failed) async {
    final external = sl<ExternalAuthService>();
    if (!await external.hasSession()) return false;

    // An earlier 401 may have brought a new token while this request was on
    // its way.
    final current = await _readToken();
    if (current != null &&
        failed.headers['Authorization'] != 'Bearer $current') {
      return true;
    }

    final token = await external.refresh();
    if (token == null) return false;
    await _writeToken(token);
    return true;
  }

  /// Whether the backend still accepts the login after it has refused [failed].
  ///
  /// It also answers 401 for things that belong to someone else, or do not
  /// exist any more. If it cannot be reached now, the login may still be good.
  Future<bool> _isStillLoggedIn(RequestOptions failed) async {
    const me = '${ApiConfig.users}/me';
    if (failed.path == me || _loginPaths.contains(failed.path)) return false;
    final token = await _readToken();
    if (token == null || token.isEmpty) return false;
    try {
      // Not with _dio, which would handle a refusal like any other.
      await Dio(BaseOptions(
        baseUrl: _dio.options.baseUrl,
        connectTimeout: _dio.options.connectTimeout,
        receiveTimeout: _dio.options.receiveTimeout,
        headers: {'Authorization': 'Bearer $token'},
      )).get<dynamic>(me);
      return true;
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      return code != 401 && code != 403;
    }
  }

  static void resetAuthSuppression() {
    _suppressAuthHeader = false;
  }

  ApiClient._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: const Duration(seconds: 25),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        AppLog.d(
            '[ApiClient] onRequest method=${options.method} uri=${options.baseUrl}${options.path} query=${options.queryParameters} suppressAuth=$_suppressAuthHeader');
        if (_suppressAuthHeader || options.path == ApiConfig.authConfig) {
          AppLog.d('[ApiClient] auth header suppressed for ${options.path}');
          handler.next(options);
          return;
        }
        var token = await _readToken();
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
          AppLog.d('[ApiClient] auth header attached for ${options.path}');
        } else {
          AppLog.d('[ApiClient] no token available for ${options.path}');
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        // Unwrap ApiResponse { result, message }
        final data = response.data;
        if (data is Map && data.containsKey('result')) {
          response.data = data['result'];
        }
        handler.next(response);
      },
      onError: (DioException err, handler) async {
        final code = err.response?.statusCode;
        final request = err.requestOptions;
        if (request.path == ApiConfig.authConfig) {
          // Older backends answer 401 here. That says nothing about the session.
          handler.next(err);
          return;
        }
        if (code == 401 &&
            !_isAutoSigningOut &&
            request.extra[_renewedFlag] != true &&
            !_loginPaths.contains(request.path)) {
          try {
            if (await _renewToken(request)) {
              AppLog.d('[ApiClient] token renewed; retrying ${request.path}');
              request.extra[_renewedFlag] = true;
              handler.resolve(await _dio.fetch<dynamic>(request));
              return;
            }
          } on DioException catch (retryError) {
            handler.next(retryError);
            return;
          } catch (_) {
            AppLog.d('[ApiClient] token renewal failed; keeping the session');
            handler.next(err);
            return;
          }
        }
        if (code == 401 || code == 403) {
          AppLog.d(
              '[ApiClient] onError auth-failure code=$code path=${err.requestOptions.path} autoSigningOut=$_isAutoSigningOut');
        }
        // The other requests that fail at the same time wait here as well.
        if ((code == 401 || code == 403) &&
            !_isAutoSigningOut &&
            !await _isStillLoggedIn(request) &&
            !_isAutoSigningOut) {
          _isAutoSigningOut = true;
          _suppressAuthHeader = true;
          AppLog.d('[ApiClient] auto-signout: start');
          try {
            // Perform a full logout to remove any persisted tokens and
            // reset in-memory/session state. This prevents the login
            // page from immediately redirecting back to home due to a
            // lingering token, which can cause a navigation loop.
            await sl<SessionService>().logout();
            AppLog.d('[ApiClient] auto-signout: logout complete');
          } catch (_) {
            AppLog.d('[ApiClient] auto-signout: logout failed (ignored)');
            // ignore
          }

          try {
            final state = WidgetUtil.globalHomeTabState;
            if (state != null && state.mounted) {
              final currentRoute = ModalRoute.of(state.context)?.settings.name;
              if (currentRoute != '/login') {
                AppLog.d(
                    '[ApiClient] auto-signout: navigating to /login from route=$currentRoute');
                Navigator.of(state.context).pushNamedAndRemoveUntil(
                  '/login',
                  (route) => false,
                );
              } else {
                AppLog.d(
                    '[ApiClient] auto-signout: already on /login; skipping navigation');
              }
            } else {
              AppLog.d(
                  '[ApiClient] auto-signout: no globalHomeTabState available; cannot navigate');
            }
          } catch (_) {
            AppLog.d('[ApiClient] auto-signout: navigation failed (ignored)');
            // ignore
          } finally {
            AppLog.d('[ApiClient] auto-signout: end');
            _isAutoSigningOut = false;
            _suppressAuthHeader = false;
          }
        }
        handler.next(err);
      },
    ));
  }

  void updateBaseUrl(String url) {
    _dio.options.baseUrl = url;
    AppLog.d('[ApiClient] Base URL updated to: $url');
  }

  Dio get dio => _dio;

  Future<T> get<T>(String path, {Map<String, dynamic>? query, CancelToken? cancelToken}) async {
    AppLog.d(
        '[ApiClient] GET dispatch path=$path query=$query baseUrl=${_dio.options.baseUrl}');
    final res = await _dio.get(path, queryParameters: query, cancelToken: cancelToken);
    AppLog.d('[ApiClient] GET response path=$path status=${res.statusCode}');
    return res.data as T;
  }

  Future<T> post<T>(String path, {dynamic data}) async {
    final res = await _dio.post(path, data: data);
    return res.data as T;
  }

  Future<T> put<T>(String path, {dynamic data}) async {
    final res = await _dio.put(path, data: data);
    return res.data as T;
  }

  Future<T> patch<T>(String path, {dynamic data}) async {
    final res = await _dio.patch(path, data: data);
    return res.data as T;
  }

  Future<T> delete<T>(String path) async {
    final res = await _dio.delete(path);
    return res.data as T;
  }
}
