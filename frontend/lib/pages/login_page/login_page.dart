import 'package:tracko/component/menu_bar.dart' as TrackoMenuBar;
import 'package:flutter/material.dart';
import 'package:tracko/services/auth_service.dart';
import 'package:dio/dio.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/pages/backend_setup_page/backend_setup_page.dart';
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
    final reopen = kIsWeb && _waitingForBrowser;
    final enabled = !_submitting &&
        !_checkingExistingSession &&
        (!_waitingForBrowser || reopen);
    // Looks like the Login button when it is the only way to log in.
    final primary = !_options.localLoginEnabled;
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const Key('login_external'),
        style: OutlinedButton.styleFrom(
          foregroundColor:
              primary ? Theme.of(context).colorScheme.onPrimary : color,
          backgroundColor: primary ? color : null,
          side: BorderSide(color: color),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: enabled ? () => _signInWithBrowser(server) : null,
        icon: const Icon(Icons.login),
        label: const Text('Sign in with SSO'),
      ),
    );
  }

  Widget _loggingIn() {
    return const Padding(
      padding: EdgeInsets.only(top: 20),
      child: Column(
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 24),
          Text(
            'Logging you in…',
            key: Key('login_finishing'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_finishingLogin) return _loggingIn();
    final external = _options.external;
    return Form(
      key: _formKey,
      child: Column(
        children: <Widget>[
          const SizedBox(height: 20),
          if (_checkingExistingSession)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_options.localLoginEnabled) ...[
            TextFormField(
              key: const Key('login_email'),
              controller: _usernameController,
              decoration: InputDecoration(
                labelText: 'Email',
                prefixIcon: const Icon(Icons.email_outlined),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade400),
                ),
              ),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username, AutofillHints.email],
              autocorrect: false,
              enableSuggestions: false,
              validator: (value) {
                if (value?.isEmpty ?? true) {
                  return 'Email is required';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            TextFormField(
              key: const Key('login_password'),
              controller: _passwordController,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade400),
                ),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword
                      ? Icons.visibility
                      : Icons.visibility_off),
                ),
              ),
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              autocorrect: false,
              enableSuggestions: false,
              onFieldSubmitted: (_) => _submit(),
              validator: (value) {
                if (value?.isEmpty ?? true) {
                  return 'Password is required';
                }
                return null;
              },
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('login_submit'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 2,
                ),
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        'Login',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
          if (external != null) ...[
            const SizedBox(height: 16),
            _browserButton(external),
          ],
          if (external == null && !_options.localLoginEnabled)
            const Text('This server does not offer a way to log in.'),
          const SizedBox(height: 16),
          if (!ApiConfig.isProduction)
            TextButton.icon(
              onPressed: _submitting || _waitingForBrowser
                  ? null
                  : () async {
                      await ApiConfig.reset();
                      if (context.mounted) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                              builder: (context) => const BackendSetupPage()),
                        );
                      }
                    },
              icon: const Icon(Icons.settings_ethernet),
              label: const Text('Change Backend URL'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.grey,
              ),
            ),
        ],
      ),
    );
  }
}
