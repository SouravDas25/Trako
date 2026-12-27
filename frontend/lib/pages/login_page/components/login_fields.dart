import 'package:flutter/material.dart';

/// A field of the login form that must not stay empty.
class LoginField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool isObscured;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final List<String> autofillHints;

  /// Null if another field comes next.
  final VoidCallback? onSubmit;

  const LoginField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    required this.autofillHints,
    this.isObscured = false,
    this.suffixIcon,
    this.keyboardType,
    this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(borderRadius: radius),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: Colors.grey.shade400),
        ),
        suffixIcon: suffixIcon,
      ),
      obscureText: isObscured,
      keyboardType: keyboardType,
      textInputAction:
          onSubmit == null ? TextInputAction.next : TextInputAction.done,
      autofillHints: autofillHints,
      autocorrect: false,
      enableSuggestions: false,
      onFieldSubmitted: onSubmit == null ? null : (_) => onSubmit!(),
      validator: (value) =>
          value?.isEmpty ?? true ? '$label is required' : null,
    );
  }
}

/// Logs in with what is filled in. Shows its progress instead of the text.
class LoginButton extends StatelessWidget {
  final bool isBusy;
  final VoidCallback onPressed;

  const LoginButton({super.key, required this.isBusy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        key: const Key('login_submit'),
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 2,
        ),
        onPressed: isBusy ? null : onPressed,
        child: isBusy
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : const Text(
                'Login',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
      ),
    );
  }
}

/// Logs in through the page of another server.
class BrowserLoginButton extends StatelessWidget {
  /// Looks like [LoginButton], for when it is the only way to log in.
  final bool isPrimary;

  /// Null while it cannot be used.
  final VoidCallback? onPressed;

  const BrowserLoginButton(
      {super.key, required this.isPrimary, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const Key('login_external'),
        style: OutlinedButton.styleFrom(
          foregroundColor: isPrimary ? colors.onPrimary : colors.primary,
          backgroundColor: isPrimary ? colors.primary : null,
          side: BorderSide(color: colors.primary),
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
        onPressed: onPressed,
        icon: const Icon(Icons.login),
        label: const Text('Sign in with SSO'),
      ),
    );
  }
}

/// Shown between the page of the other server and Home.
class FinishingLogin extends StatelessWidget {
  const FinishingLogin({super.key});

  @override
  Widget build(BuildContext context) {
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
}
