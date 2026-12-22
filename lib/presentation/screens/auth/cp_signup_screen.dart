import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// Mirrors web `app/auth/cp/signup/page.tsx`: `POST /auth/register` with `role: CP` and CP fields.
class CpSignupScreen extends ConsumerStatefulWidget {
  const CpSignupScreen({super.key});

  @override
  ConsumerState<CpSignupScreen> createState() => _CpSignupScreenState();
}

class _CpSignupScreenState extends ConsumerState<CpSignupScreen> {
  final _fullName = TextEditingController();
  final _companyName = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _reraNumber = TextEditingController();
  final _reraId = TextEditingController();
  final _cpId = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool _submitting = false;

  @override
  void dispose() {
    _fullName.dispose();
    _companyName.dispose();
    _email.dispose();
    _phone.dispose();
    _reraNumber.dispose();
    _reraId.dispose();
    _cpId.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final fn = _fullName.text.trim();
    final parts = fn.split(RegExp(r'\s+'));
    final firstName = parts.isNotEmpty ? parts.first : '';
    final lastName = parts.length > 1 ? parts.sublist(1).join(' ') : '';

    // Only two fields are mandatory: full name and phone. Everything else may
    // be left blank. Password is the one exception the app cannot relax — the
    // API rejects any body without one ("Phone and password are required"),
    // and a CP with no password could never sign in afterwards.
    if (fn.isEmpty || _phone.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFC65B46),
          content: Text('Please enter your full name and phone number'),
        ),
      );
      return;
    }
    if (_password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFC65B46),
          content: Text('Please set a password so you can sign in later'),
        ),
      );
      return;
    }
    // Format checks cover the required fields. E-mail is required too: CP
    // Forgot Password works by e-mail only, so a partner who signed up
    // without one could never reset a forgotten password.
    final formatErr =
        Validators.nameError(fn, field: 'full name') ??
        Validators.phoneError(_phone.text) ??
        Validators.emailError(_email.text);
    if (formatErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFC65B46),
          content: Text(formatErr),
        ),
      );
      return;
    }
    // Confirm-password is optional too; only enforce a match when it is filled.
    if (_confirmPassword.text.isNotEmpty &&
        _password.text != _confirmPassword.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFC65B46),
          content: Text('Passwords do not match'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final api = ref.read(apiClientProvider);
      // Only full name + phone are user-required now, so every other value
      // may be blank. An empty optional field is omitted from the body
      // entirely rather than posted as "" — the server should not have to
      // store or format-check blank strings.
      final body = <String, dynamic>{
        'phone': _phone.text.trim(),
        'password': _password.text,
        'role': 'CP',
        'firstName': firstName,
      };
      void putIfFilled(String key, String value) {
        final v = value.trim();
        if (v.isNotEmpty) body[key] = v;
      }

      putIfFilled('lastName', lastName);
      putIfFilled('email', _email.text);
      putIfFilled('companyName', _companyName.text);
      putIfFilled('reraNumber', _reraNumber.text);
      putIfFilled('reraId', _reraId.text);
      putIfFilled('cpId', _cpId.text);

      final res = await api.register(body);
      if (!mounted) return;
      // Any 2xx with the server's status:true is a success (a 200 used to be
      // shown as "failed" although the account had been created).
      final code = res.statusCode ?? 0;
      if (code >= 200 &&
          code < 300 &&
          res.data is Map &&
          res.data['status'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF163A2C),
            content: Text('Registration successful! Please login.'),
          ),
        );
        final fromGuest =
            GoRouterState.of(context).uri.queryParameters['from'] == 'guest';
        context.go('/auth/cp/login${fromGuest ? '?from=guest' : ''}');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(
              res.data['message']?.toString() ?? 'Registration failed',
            ),
          ),
        );
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            // The server's reason when it gives one, else a plain sentence —
            // never Dio's raw dump.
            content: Text(
              friendlyApiError(
                e,
                fallback: 'Registration failed. Please try again.',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFC65B46),
            content: Text('Registration failed. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fromGuest =
        GoRouterState.of(context).uri.queryParameters['from'] == 'guest';

    return Scaffold(
      backgroundColor: const Color(0xFF0C312B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  if (fromGuest) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        onTap: () => context.go('/home'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.chevronLeft,
                                color: Colors.white,
                                size: 15,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'BACK TO GUEST PORTAL',
                                style: GoogleFonts.gelasio(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                  letterSpacing: 2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      onPressed: () => context.go(
                        '/auth/cp/login${fromGuest ? '?from=guest' : ''}',
                      ),
                      icon: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.1),
                          ),
                        ),
                        child: const Icon(
                          LucideIcons.chevronLeft,
                          color: Colors.white70,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'PARTNER\nREGISTRATION',
                    style: GoogleFonts.gelasio(
                      fontSize: 42,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.1,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'JOIN M4 FAMILY CHANNEL PARTNER NETWORK',
                    style: GoogleFonts.gelasio(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white70,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 48),
                  _section('PERSONAL INFORMATION'),
                  _CpField(
                    label: 'FULL NAME *',
                    controller: _fullName,
                    icon: LucideIcons.user,
                    keyboard: TextInputType.name,
                    inputFormatters: Validators.nameFormatters,
                    hint: 'Enter Full Name',
                  ),
                  _CpField(
                    label: 'COMPANY NAME',
                    controller: _companyName,
                    icon: LucideIcons.building2,
                    hint: 'Enter Company Name',
                  ),
                  _CpField(
                    label: 'EMAIL *',
                    controller: _email,
                    icon: LucideIcons.mail,
                    keyboard: TextInputType.emailAddress,
                    inputFormatters: Validators.emailFormatters,
                    hint: 'Enter Email Address',
                  ),
                  _CpField(
                    label: 'PHONE *',
                    controller: _phone,
                    icon: LucideIcons.phone,
                    keyboard: TextInputType.phone,
                    inputFormatters: Validators.phoneFormatters,
                    hint: 'Enter Mobile Number',
                  ),
                  const SizedBox(height: 24),
                  _section('RERA CREDENTIALS'),
                  _CpField(
                    label: 'RERA NUMBER',
                    controller: _reraNumber,
                    icon: LucideIcons.fileText,
                    hint: 'Enter RERA Number',
                  ),
                  _CpField(
                    label: 'RERA ID',
                    controller: _reraId,
                    icon: LucideIcons.fileText,
                    hint: 'Enter RERA ID',
                  ),
                  const SizedBox(height: 24),
                  _section('ACCOUNT SETUP'),
                  _CpField(
                    label: 'CHANNEL PARTNER ID',
                    controller: _cpId,
                    icon: LucideIcons.sparkles,
                    hint: 'Enter Channel Partner ID',
                  ),
                  _CpField(
                    label: 'PASSWORD',
                    controller: _password,
                    icon: LucideIcons.lock,
                    obscure: true,
                    hint: 'Enter Password',
                  ),
                  _CpField(
                    label: 'CONFIRM PASSWORD',
                    controller: _confirmPassword,
                    icon: LucideIcons.lock,
                    obscure: true,
                    hint: 'Confirm Password',
                  ),
                  const SizedBox(height: 48),
                  SizedBox(
                    height: 64,
                    child: FilledButton(
                      onPressed: _submitting ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFF4EFE3),
                        foregroundColor: const Color(0xFF0C312B),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                                // Deep green: white was invisible on the cream
                                // button, so loading looked like a frozen screen.
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFF0C312B),
                                ),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'COMPLETE REGISTRATION',
                                      style: GoogleFonts.gelasio(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.arrowRight,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextButton(
                    onPressed: () => context.go(
                      '/auth/cp/login${fromGuest ? '?from=guest' : ''}',
                    ),
                    child: Text(
                      'ALREADY HAVE AN ACCOUNT? LOGIN',
                      style: GoogleFonts.gelasio(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white70,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      t,
      style: GoogleFonts.gelasio(
        fontSize: 10,
        fontWeight: FontWeight.bold,
        color: const Color(0xFFF4EFE3),
        letterSpacing: 2,
      ),
    ),
  );
}

class _CpField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final IconData icon;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? inputFormatters;

  const _CpField({
    required this.label,
    required this.controller,
    required this.icon,
    this.hint,
    this.obscure = false,
    this.keyboard,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.gelasio(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: Colors.white70,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: keyboard,
            inputFormatters: inputFormatters,
            // On the black field the default (theme-primary) cursor was
            // invisible — force a visible white caret when the field is tapped.
            cursorColor: Colors.white,
            cursorWidth: 2,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.68)),
              prefixIcon: Icon(icon, color: Colors.white54, size: 20),
              filled: true,
              fillColor: Colors.black.withValues(alpha: 0.4),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
