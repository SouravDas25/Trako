import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/main.dart' as app;
import 'package:tracko/pages/settings_page/settings_page.dart';
import 'package:tracko/repositories/account_repository.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:tracko/repositories/user_repository.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/services/api_client.dart';
import 'package:tracko/services/auth_service.dart';

import 'app_test.dart' show seedEmail, useTallViewport, waitFor;

final Finder _homeFinder = find.byKey(const Key('home_scaffold'));

/// The browser login button, once it can be pressed.
final Finder _browserLoginFinder = find.byWidgetPredicate(
  (widget) =>
      widget is ButtonStyleButton &&
      widget.key == const Key('login_external') &&
      widget.enabled,
  description: 'enabled browser login button',
);

/// Steers e2e_auth_server.py, which run_e2e_test.py starts and which stands in
/// for the external auth server.
class _AuthServer {
  static final _dio = Dio(BaseOptions(baseUrl: 'http://localhost:9400'));

  static Future<void> set(Map<String, Object?> settings) =>
      _dio.post<dynamic>('/control', data: settings);

  static Future<Map<String, dynamic>> _status() async =>
      (await _dio.get<Map<String, dynamic>>('/control')).data!;

  static Future<int> refreshRequests() async =>
      (await _status())['refresh_requests'] as int;

  /// Logins whose refresh token still works.
  static Future<int> openSessions() async =>
      (await _status())['open_sessions'] as int;

  static Future<String> expiredAccessToken() async =>
      (await _status())['expired_access_token'] as String;
}

int _requestsInFlight = 0;

/// Waits for the requests that a page sends when it opens, so that a scenario
/// only breaks its own requests.
Future<void> _waitForQuietNetwork(WidgetTester tester) async {
  for (var quiet = 0; quiet < 3;) {
    await tester.pump(const Duration(milliseconds: 100));
    quiet = _requestsInFlight <= 0 ? quiet + 1 : 0;
  }
}

/// A page that was left stays in the tree until its exit animation has ended.
Future<void> _waitUntilGone(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (finder.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(end)) {
      throw TestFailure('Still shown: ${finder.description}');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _bootToLogin(WidgetTester tester) async {
  await sl<SessionService>().logout();
  app.main();
  await waitFor(tester, _browserLoginFinder);
}

Future<void> _pressBrowserLogin(WidgetTester tester) async {
  await tester.ensureVisible(_browserLoginFinder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(_browserLoginFinder);
}

Future<void> _logInWithBrowser(WidgetTester tester) async {
  await _bootToLogin(tester);
  await _pressBrowserLogin(tester);
  await waitFor(tester, _homeFinder);
  await _waitForQuietNetwork(tester);
}

Future<String?> _storedToken() async =>
    (await SharedPreferences.getInstance()).getString('jwt_token');

/// What waiting for the access token to run out would do.
Future<void> _expireAccessToken() async {
  final expired = await _AuthServer.expiredAccessToken();
  await (await SharedPreferences.getInstance()).setString('jwt_token', expired);
}

void externalLoginScenarios() {
  group('Login through an external auth server', () {
    setUpAll(() async {
      await setupDI();
      sl<ApiClient>().dio.interceptors.insert(
            0,
            InterceptorsWrapper(
              onRequest: (options, handler) {
                _requestsInFlight++;
                handler.next(options);
              },
              onResponse: (response, handler) {
                _requestsInFlight--;
                handler.next(response);
              },
              onError: (error, handler) {
                _requestsInFlight--;
                handler.next(error);
              },
            ),
          );
    });

    setUp(() => _AuthServer.set({
          'subject': 'e2e-user',
          'token_failure': null,
          'refresh_delay': 0,
          'login_delay': 0,
        }));

    testWidgets('browser login shows the linked user, and sign-out ends it',
        (WidgetTester tester) async {
      await _bootToLogin(tester);
      expect(find.byKey(const Key('login_password')), findsOneWidget);
      await _pressBrowserLogin(tester);
      await waitFor(tester, _homeFinder);
      expect(await _AuthServer.openSessions(), 1);

      await tester.tap(find.byTooltip('Settings'));
      await waitFor(tester, find.text(seedEmail));

      final signOut = find.text('Sign-out');
      await tester.scrollUntilVisible(
        signOut,
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(signOut);
      await waitFor(tester, _browserLoginFinder);
      expect(await _storedToken(), isNull);
      expect(await _AuthServer.openSessions(), 0);
    });

    testWidgets('shows that it is logging in after the login page',
        (WidgetTester tester) async {
      final loader = find.byKey(const Key('login_finishing'));
      await _bootToLogin(tester);
      await _AuthServer.set({'login_delay': 2});
      await _pressBrowserLogin(tester);

      await waitFor(tester, loader);
      expect(find.byKey(const Key('login_password')), findsNothing);
      await waitFor(tester, _homeFinder);
      await _waitForQuietNetwork(tester);
    });

    testWidgets('a login that fails after the login page brings the form back',
        (WidgetTester tester) async {
      await _bootToLogin(tester);
      await _AuthServer.set({
        'login_delay': 2,
        'token_failure': {'status': 400, 'error': 'server_error'},
      });
      await _pressBrowserLogin(tester);
      await waitFor(tester, find.byKey(const Key('login_finishing')));
      await waitFor(tester, find.byKey(const Key('login_password')));
    });

    testWidgets('sign-out does not wait long for the auth server',
        (WidgetTester tester) async {
      await _logInWithBrowser(tester);
      await _AuthServer.set({'refresh_delay': 15});

      final watch = Stopwatch()..start();
      await sl<SessionService>().logout();
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
      expect(await _storedToken(), isNull);
      expect(await sl<AuthService>().hasServerSession(), isFalse);

      await _AuthServer.set({'revoke_sessions': true});
    });

    testWidgets('requests that expire together share one refresh',
        (WidgetTester tester) async {
      await _logInWithBrowser(tester);
      // Holds the refresh open until every request has had its 401.
      await _AuthServer.set({'refresh_delay': 0.5});
      final before = await _AuthServer.refreshRequests();

      await _expireAccessToken();
      await Future.wait<Object>([
        sl<UserRepository>().getMe(),
        sl<AccountRepository>().getAllAccounts(),
        sl<AccountRepository>().getAccountBalances(),
        sl<CategoryRepository>().getAll(),
      ]);
      expect(await _AuthServer.refreshRequests(), before + 1);

      // Each refresh token works once, so this needs the new one.
      await _expireAccessToken();
      await sl<UserRepository>().getMe();
      expect(await _AuthServer.refreshRequests(), before + 2);

      await tester.pump();
      expect(_homeFinder, findsOneWidget);
    });

    testWidgets('a temporary refresh failure does not sign the user out',
        (WidgetTester tester) async {
      await _logInWithBrowser(tester);
      await _expireAccessToken();

      for (final failure in [
        {'status': 503, 'error': 'temporarily_unavailable'},
        {'status': 400, 'error': 'server_error'},
      ]) {
        await _AuthServer.set({'token_failure': failure});
        await expectLater(
            sl<UserRepository>().getMe(), throwsA(isA<DioException>()));
        await tester.pump(const Duration(milliseconds: 300));
        expect(_homeFinder, findsOneWidget);
      }

      await _AuthServer.set({'token_failure': null});
      expect((await sl<UserRepository>().getMe()).email, seedEmail);
    });

    testWidgets('a session that the auth server ended goes back to login',
        (WidgetTester tester) async {
      await _logInWithBrowser(tester);
      await _AuthServer.set({'revoke_sessions': true});
      await _expireAccessToken();

      await expectLater(
          sl<UserRepository>().getMe(), throwsA(isA<DioException>()));
      await waitFor(tester, _browserLoginFinder);
      await _waitUntilGone(tester, _homeFinder);
      expect(await _storedToken(), isNull);
    });

    testWidgets('the first login of a new user opens a new account',
        (WidgetTester tester) async {
      await _AuthServer.set({'subject': 'new-user'});
      await _logInWithBrowser(tester);

      expect((await sl<UserRepository>().getMe()).email, 'new-user@example.com');
      expect(await sl<AccountRepository>().getAllAccounts(), isEmpty);
    });

    testWidgets('a user without accounts is told that there are none',
        (WidgetTester tester) async {
      useTallViewport(tester);
      await _AuthServer.set({'subject': 'new-user'});
      await _logInWithBrowser(tester);
      expect(await sl<AccountRepository>().getAllAccounts(), isEmpty);

      await tester.tap(find.widgetWithText(NavigationDestination, 'Accounts'));
      await waitFor(tester, find.text('No accounts found'),
          timeout: const Duration(seconds: 10));
    });

    testWidgets('an account with an unverified email is refused',
        (WidgetTester tester) async {
      await _AuthServer.set({'subject': 'unverified-user'});
      await _bootToLogin(tester);
      await _pressBrowserLogin(tester);

      await waitFor(tester,
          find.textContaining('Tracko could not open an account'));
      expect(_homeFinder, findsNothing);
      expect(await _storedToken(), isNull);
    });

    testWidgets('an account that the auth server refuses is told so',
        (WidgetTester tester) async {
      await _AuthServer.set({
        'token_failure': {'status': 400, 'error': 'invalid_request'},
      });
      await _bootToLogin(tester);
      await _pressBrowserLogin(tester);

      await waitFor(
          tester, find.text('Your account does not have access to this app.'));
      expect(await _storedToken(), isNull);
    });
  });
}
