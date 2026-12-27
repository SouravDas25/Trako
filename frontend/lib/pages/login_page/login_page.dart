import 'package:tracko/component/menu_bar.dart' as TrackoMenuBar;
import 'package:flutter/material.dart';
import 'package:tracko/services/auth_service.dart';
import 'package:dio/dio.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/pages/backend_setup_page/backend_setup_page.dart';
import 'package:tracko/pages/login_page/components/login_fields.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/services/SessionService.dart';
import 'package:tracko/services/external_auth_service.dart';
import 'package:flutter/foundation.dart';

class LoginPage extends StatelessWidget {
  LoginPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;

    return Scaffold(
        appBar: TrackoMenuBar.MenuBar(),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600, minWidth: 200),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView(children: [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: screenHeight * 0.1),
                  child: Image.asset(
                    "assets/images/expense-icon.png",
                    height: screenHeight * 0.30,
                    fit: BoxFit.contain,
                  ),
                ),
                LoginForm(),
              ]),
            ),
          ),
        ));
  }
}

class LoginForm extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return _LoginPage();
  }
}

class _LoginPage extends State<LoginForm> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _submitting = false;
  bool _obscurePassword = true;
  bool _checkingExistingSession = false;
  bool _waitingForBrowser = false;
  bool _finishingLogin = false;
  LoginOptions _options = LoginOptions.passwordOnly;

  @override
  void initState() {
    super.initState();
    _loadOptions();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      AppLog.d('[LoginPage] session-check: start');
      setState(() => _checkingExistingSession = true);
      try {
        final hasToken = await sl<AuthService>().isLoggedIn();
        AppLog.d('[LoginPage] session-check: hasToken=$hasToken');
        if (!mounted) return;
        if (!hasToken) {
          AppLog.d('[LoginPage] session-check: no token; stay on /login');
          return;
        }

        AppLog.d('[LoginPage] session-check: verifying token via /me');
        await sl<SessionService>().fetchMe(forceRefresh: true);
        AppLog.d('[LoginPage] session-check: /me success; navigating to /home');
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/home');
      } catch (_) {
        if (await sl<AuthService>().hasServerSession()) {
          // ApiClient ends a session that the auth server rejects. This one may
          // still be good, for example when that server is down right now.
          AppLog.d('[LoginPage] session-check: /me failed; keeping session');
          _showError('Could not check your session. Please try again.');
          return;
        }
        AppLog.d(
            '[LoginPage] session-check: /me failed; logging out and staying on /login');
        try {
          await sl<SessionService>().logout();
          AppLog.d('[LoginPage] session-check: logout complete');
        } catch (_) {
          AppLog.d('[LoginPage] session-check: logout failed (ignored)');
          // ignore
        }
      } finally {
        AppLog.d('[LoginPage] session-check: end');
        if (mounted) setState(() => _checkingExistingSession = false);
      }
    });
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final options = await sl<ExternalAuthService>().loadOptions();
    if (mounted) setState(() => _options = options);
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _friendlyError(Object e) {
    if (e is DioException) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return 'Connection timed out. Please try again.';
      }
      if (e.type == DioExceptionType.connectionError) {
        return 'No internet connection. Please check your network.';
      }
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        return 'Invalid email or password.';
      }
    }
    return 'Login failed. Please try again.';
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _submitting = true);
    try {
      AppLog.d('[LoginPage] submit: start');
      final auth = sl<AuthService>();
      final token = await auth.signInBasic(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
      if (token != null && token.isNotEmpty) {
        AppLog.d('[LoginPage] submit: token received; fetching /me');
        await sl<SessionService>().fetchMe(forceRefresh: true);
        AppLog.d('[LoginPage] submit: /me success; navigating to /home');

        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        AppLog.d(
            '[LoginPage] submit: empty token; showing invalid credentials');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid email or password.')),
        );
      }
    } catch (e) {
      AppLog.d('[LoginPage] submit: failed error=$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e))),
      );
    } finally {
      AppLog.d('[LoginPage] submit: end');
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _signInWithBrowser(ExternalAuthServer server) async {
    if (_waitingForBrowser) {
      await sl<ExternalAuthService>().reopenBrowser();
      return;
    }

    setState(() => _waitingForBrowser = true);
    var loggedIn = false;
    try {
      final token = await sl<AuthService>().signInWithServer(
        server,
        onReturn: () {
          if (mounted) setState(() => _finishingLogin = true);
        },
      );
      if (token == null) return;
      await sl<SessionService>().fetchMe(forceRefresh: true);
      if (!mounted) return;
      loggedIn = true;
      Navigator.pushReplacementNamed(context, '/home');
    } on ExternalAuthException catch (e) {
      _showError(e.message);
    } catch (e) {
      // Only the type: the error itself can contain a token.
      AppLog.d('[LoginPage] browser sign-in failed: ${e.runtimeType}');
      final status = e is DioException ? e.response?.statusCode : null;
      if (status == 401 || status == 403) {
        await sl<SessionService>().logout();
        _showError(
            'Tracko could not open an account for this sign-in. Please ask your administrator.');
      } else {
        _showError(_friendlyError(e));
      }
    } finally {
      if (mounted) {
        setState(() {
          _waitingForBrowser = false;
          // Stays until the home page covers it, so the form does not flash up.
          _finishingLogin = loggedIn;
        });
      }
    }
  }

  Widget _browserButton(ExternalAuthServer server) {
    // On web the user may have closed the login page without the app noticing,
    // so the button stays usable and opens it again.
    final canUse = kIsWeb || !_waitingForBrowser;
    final isBusy = _submitting || _checkingExistingSession;
    return BrowserLoginButton(
      isPrimary: !_options.localLoginEnabled,
      onPressed: canUse && !isBusy ? () => _signInWithBrowser(server) : null,
    );
  }

  Future<void> _changeBackend() async {
    await ApiConfig.reset();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const BackendSetupPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_finishingLogin) return const FinishingLogin();
    final external = _options.external;
    return Form(
      key: _formKey,
      child: Column(
        children: [
          const SizedBox(height: 20),
          if (_checkingExistingSession)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_options.localLoginEnabled) ..._passwordLogin(),
          if (external != null) ...[
            const SizedBox(height: 16),
            _browserButton(external),
          ],
          if (external == null && !_options.localLoginEnabled)
            const Text('This server does not offer a way to log in.'),
          const SizedBox(height: 16),
          if (!ApiConfig.isProduction)
            TextButton.icon(
              onPressed:
                  _submitting || _waitingForBrowser ? null : _changeBackend,
              icon: const Icon(Icons.settings_ethernet),
              label: const Text('Change Backend URL'),
              style: TextButton.styleFrom(foregroundColor: Colors.grey),
            ),
        ],
      ),
    );
  }

  List<Widget> _passwordLogin() => [
        LoginField(
          key: const Key('login_email'),
          controller: _usernameController,
          label: 'Email',
          icon: Icons.email_outlined,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
        ),
        const SizedBox(height: 20),
        LoginField(
          key: const Key('login_password'),
          controller: _passwordController,
          label: 'Password',
          icon: Icons.lock_outline,
          isObscured: _obscurePassword,
          autofillHints: const [AutofillHints.password],
          suffixIcon: IconButton(
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off),
          ),
          onSubmit: _submit,
        ),
        const SizedBox(height: 30),
        LoginButton(isBusy: _submitting, onPressed: _submit),
      ];
}
