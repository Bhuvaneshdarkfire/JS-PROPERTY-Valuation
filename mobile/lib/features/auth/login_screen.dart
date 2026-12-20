import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';

/// What went wrong on sign-in, mapped from the server's error.
enum LoginIssue { invalid, locked, offline, deactivated, notEngineer, other }

LoginIssue loginIssueOf(Object e) {
  if (e is! ApiException) return LoginIssue.other;
  if (e.code == 'ACCOUNT_LOCKED') return LoginIssue.locked;
  if (e.code == 'NOT_ENGINEER') return LoginIssue.notEngineer;
  if (e.isNetwork) return LoginIssue.offline;
  if (e.statusCode == 401 && e.message.toLowerCase().contains('disabled')) return LoginIssue.deactivated;
  if (e.statusCode == 401) return LoginIssue.invalid;
  return LoginIssue.other;
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _obscure = true;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).login(_email.text, _password.text);
      // First download of assigned cases; failures are surfaced on the dashboard.
      ref.read(syncControllerProvider.notifier).sync();
    } catch (e) {
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _alert(Object error) {
    final (warn, icon, title, desc) = switch (loginIssueOf(error)) {
      LoginIssue.invalid => (false, Icons.error_outline, 'Wrong email or password', 'Please check and try again. After 5 wrong tries the account is locked for 15 minutes.'),
      LoginIssue.locked => (true, Icons.lock_clock_outlined, 'Account locked for now', 'Too many wrong tries. Wait 15 minutes or reset your password.'),
      LoginIssue.offline => (true, Icons.wifi_off, 'No internet', 'Turn on mobile data or Wi-Fi. Signing in needs internet once.'),
      LoginIssue.deactivated => (false, Icons.person_off_outlined, 'Account turned off', 'Your access has been stopped. Please call your office.'),
      LoginIssue.notEngineer => (true, Icons.admin_panel_settings_outlined, 'Office account', 'This app is for field engineers. Please use the office website.'),
      LoginIssue.other => (false, Icons.error_outline, 'Could not sign in', error.toString()),
    };
    return Semantics(liveRegion: true, child: AlertBanner(icon: icon, title: title, text: desc, tone: warn ? Tone.warning : Tone.danger));
  }

  @override
  Widget build(BuildContext context) {
    final secure = AppConfig.apiBaseUrl.startsWith('https://');
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Graphite curved header with the brand mark.
          ClipPath(
            clipper: const CurvedBottomClipper(),
            child: Container(
              color: AppColors.graphite,
              padding: EdgeInsets.fromLTRB(24, top + 28, 24, 64),
              child: Stack(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const BrandMark(size: 76),
                    const Spacer(),
                    Pill('v${AppConfig.appVersion}', bg: AppColors.graphiteSoft, fg: const Color(0xFFC9CBCE), mono: true),
                  ]),
                  const SizedBox(height: 22),
                  const Text('Welcome Back!', style: TextStyle(fontFamily: AppFonts.display, fontSize: 30, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(height: 6),
                  const Text('Field Engineer App · JS Property Valuation', style: AppText.onDarkBody),
                ]),
              ]),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Form(
                    key: _form,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      GlassCard(
                        padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
                        child: AutofillGroup(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (_error != null) ...[_alert(_error!), const SizedBox(height: 16)],
                            const Text('Email', style: AppText.labelLg),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              textInputAction: TextInputAction.next,
                              style: AppText.bodyLg,
                              decoration: const InputDecoration(hintText: 'engineer@company.com', prefixIcon: Icon(Icons.person_outline)),
                              validator: (v) => v == null || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim()) ? 'Enter a valid email' : null,
                            ),
                            const SizedBox(height: 16),
                            const Text('Password', style: AppText.labelLg),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _password,
                              obscureText: _obscure,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              style: AppText.bodyLg,
                              decoration: InputDecoration(
                                hintText: 'Your password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _obscure ? 'Show password' : 'Hide password',
                                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                ),
                              ),
                              validator: (v) => v == null || v.isEmpty ? 'Password is required' : null,
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(onPressed: () => context.push('/forgot-password'), child: const Text('Forgot password?')),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 56,
                              child: FilledButton(
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.graphite))
                                    : const Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text('Sign in', overflow: TextOverflow.ellipsis)), SizedBox(width: 8), Icon(Icons.arrow_forward_rounded)]),
                              ),
                            ),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        key: const ValueKey('login-offline-card'),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(16)),
                        child: const Row(children: [
                          CircleAvatar(radius: 22, backgroundColor: Colors.white, child: Icon(Icons.cloud_done_outlined, color: AppColors.graphite)),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Works even without internet', style: TextStyle(fontFamily: AppFonts.display, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.graphite)),
                              SizedBox(height: 2),
                              Text('Your photos and room sizes stay saved on the phone and send when signal returns.', style: TextStyle(fontSize: 14, color: AppColors.charcoal)),
                            ]),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(secure ? Icons.verified_user_outlined : Icons.shield_outlined, size: 16, color: AppColors.textMuted),
                        const SizedBox(width: 6),
                        Flexible(child: Text(secure ? 'Safe connection · Field engineers only' : 'Field engineers only', textAlign: TextAlign.center, style: AppText.labelMd)),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Bottom edge of the login header: a gentle downward curve.
class CurvedBottomClipper extends CustomClipper<Path> {
  const CurvedBottomClipper();
  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height - 36)
    ..quadraticBezierTo(size.width / 2, size.height + 12, size.width, size.height - 36)
    ..lineTo(size.width, 0)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Request a reset code by email, then set a new password with it.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _codeSent = false, _busy = false;

  static final _pwRule = RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^A-Za-z0-9]).{8,128}$');

  Future<void> _run(Future<void> Function() f) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reset password')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Text(
              _codeSent ? 'Enter the reset code from your email and choose a new password.' : 'Enter your account email. If it exists, we will email you a reset code.',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _email,
              enabled: !_codeSent,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => v == null || !v.contains('@') ? 'Enter a valid email' : null,
            ),
            if (_codeSent) ...[
              const SizedBox(height: 14),
              TextFormField(controller: _code, decoration: const InputDecoration(labelText: 'Reset code'), validator: (v) => v == null || v.trim().length < 10 ? 'Enter the code from the email' : null),
              const SizedBox(height: 14),
              TextFormField(
                controller: _pw,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password', helperText: '8+ characters with upper & lower case, a number and a symbol', helperMaxLines: 2),
                validator: (v) => v == null || !_pwRule.hasMatch(v) ? 'Password does not meet the rules' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(controller: _pw2, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password'), validator: (v) => v != _pw.text ? 'Passwords do not match' : null),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        if (!_codeSent) {
                          await ref.read(authProvider.notifier).forgotPassword(_email.text);
                          setState(() => _codeSent = true);
                        } else {
                          await ref.read(authProvider.notifier).resetPassword(_code.text, _pw.text);
                          if (!context.mounted) return;
                          showSnack(context, 'Password updated. Please sign in.');
                          context.go('/login');
                        }
                      }),
              child: Text(_codeSent ? 'Set new password' : 'Send reset code'),
            ),
            if (_codeSent) TextButton(onPressed: () => setState(() => _codeSent = false), child: const Text('Use a different email')),
          ]),
        ),
      );
}
