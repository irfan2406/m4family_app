import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:google_fonts/google_fonts.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final int initialStep;
  final String initialRole;

  const LoginScreen({
    super.key,
    this.initialStep = 0,
    this.initialRole = 'CUSTOMER',
  });

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (index) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (index) => FocusNode());

  late int _step;
  late String _selectedRole;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep;
    _selectedRole = widget.initialRole;
  }

  @override
  void dispose() {
    _phoneController.dispose();
    for (var controller in _otpControllers) {
      controller.dispose();
    }
    for (var node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onOtpChanged(String value, int index) {
    if (value.length == 1 && index < 5) {
      _focusNodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    ref.listen(authProvider, (previous, next) {
      if (next.status == AuthStatus.authenticated) {
        context.go('/home');
      } else if (next.status == AuthStatus.error) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(next.error ?? 'Error occurred'),
              backgroundColor: Colors.redAccent,
              duration: const Duration(milliseconds: 1500),
              behavior: SnackBarBehavior.floating,
            ),
          );
      } else if (next.status == AuthStatus.otpSent) {
        setState(() => _step = 2);
      }
    });

    return Scaffold(
      backgroundColor: const Color(0xFF0C312B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Solid black background (no photo).
          const Positioned.fill(child: ColoredBox(color: Color(0xFF0C312B))),

          // Main Content
          SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32.0),
              child: Column(
                children: [
                  const SizedBox(height: 48),
                  _buildHeader(),
                  const SizedBox(height: 48),
                  _buildStepContent(authState),
                  const SizedBox(height: 48),
                  _buildFooter(),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        // Main Logo
        Image.asset(
          'assets/m4_family_logo.png',
          width: 80,
          color: M4Theme.logoCream,
        ),
      ],
    );
  }

  Widget _buildStepContent(AuthState authState) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _step == 0
          ? _buildOptions()
          : _step == 1
          ? _buildPhoneInput(authState)
          : _buildOtpInput(authState),
    );
  }

  Widget _buildOptions() {
    return Column(
      key: const ValueKey('options'),
      children: [
        _PremiumButton(
          label: 'CONTINUE WITH PHONE',
          icon: LucideIcons.phone,
          isPrimary: true,
          onTap: () => setState(() {
            _selectedRole = 'CUSTOMER';
            _step = 1;
          }),
        ),
        const SizedBox(height: 16),
        _PremiumButton(
          label: 'BROWSE AS GUEST',
          icon: LucideIcons.building2,
          onTap: () => context.go('/home'),
        ),
        const SizedBox(height: 32),
        _PremiumButton(
          label: 'CHANNEL PARTNER',
          icon: LucideIcons.sparkles,
          iconColor: Colors.white,
          onTap: () => context.push('/auth/cp/login'),
        ),
        const SizedBox(height: 12),
        _PremiumButton(
          label: 'INVESTOR PORTAL',
          icon: LucideIcons.trendingUp,
          iconColor: Colors.white,
          onTap: () => setState(() {
            _selectedRole = 'INVESTOR';
            _step = 1;
          }),
        ),
      ],
    );
  }

  Widget _buildPhoneInput(AuthState authState) {
    return Column(
      key: const ValueKey('phone'),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => context.go('/home'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.chevronLeft,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 16),
                  Text(
                    'BACK TO GUEST PORTAL',
                    style: GoogleFonts.gelasio(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      letterSpacing: 2.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 48),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PHONE GATEWAY',
              style: GoogleFonts.gelasio(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                letterSpacing: 1,
              ),
            ),
            Text(
              'SECURE MULTI-FACTOR AUTHENTICATION',
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 48),
        _LuxuryInputField(
          controller: _phoneController,
          label: 'WHATSAPP NUMBER (WITH COUNTRY CODE)',
          hint: 'Enter Mobile Number',
          icon: LucideIcons.phone,
          keyboardType: TextInputType.phone,
          inputFormatters: Validators.phoneFormatters,
        ),
        const SizedBox(height: 16),
        Text(
          'A secure one-time access token will be dispatched via WhatsApp for identity validation.',
          style: GoogleFonts.inter(
            fontSize: 10,
            color: Colors.white70,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 32),
        SizedBox(
          width: double.infinity,
          height: 64,
          child: ElevatedButton(
            onPressed: authState.status == AuthStatus.loading
                ? null
                : () {
                    final pErr = Validators.phoneError(_phoneController.text);
                    if (pErr != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(pErr),
                          backgroundColor: Colors.red.shade700,
                        ),
                      );
                      return;
                    }
                    ref
                        .read(authProvider.notifier)
                        .sendOtp(_phoneController.text, _selectedRole);
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF0C312B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: authState.status == AuthStatus.loading
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator.adaptive(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Color(0xFF0C312B),
                      ),
                      strokeWidth: 2,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'REQUEST TOKEN',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          letterSpacing: 1,
                        ),
                      ),
                      const Icon(LucideIcons.arrowRight, size: 20),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildOtpInput(AuthState authState) {
    return Column(
      key: const ValueKey('otp'),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => setState(() => _step = 1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withOpacity(0.1)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.chevronLeft,
                    color: Colors.white70,
                    size: 14,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'BACK',
                    style: GoogleFonts.inter(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                      fontSize: 9,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 32),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'FINAL CHECK',
              style: GoogleFonts.gelasio(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                letterSpacing: 1,
              ),
            ),
            Text(
              'WHATSAPP CODE SENT TO ${authState.identifier}',
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),

        if (authState.devOtp != null) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '⚡ DEV MODE — SIMULATED OTP',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        authState.devOtp!,
                        style: GoogleFonts.gelasio(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          letterSpacing: 4,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    for (int i = 0; i < 6; i++) {
                      if (i < authState.devOtp!.length) {
                        _otpControllers[i].text = authState.devOtp![i];
                      }
                    }
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withOpacity(0.2),
                  ),
                  child: const Text(
                    'AUTO-FILL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(),
          const SizedBox(height: 32),
        ],

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (index) {
            return SizedBox(
              width: 45,
              height: 60,
              child: TextField(
                controller: _otpControllers[index],
                focusNode: _focusNodes[index],
                textAlign: TextAlign.center,
                textAlignVertical: TextAlignVertical.center,
                keyboardType: TextInputType.number,
                maxLength: 1,
                cursorColor: Colors.white,
                cursorWidth: 2,
                cursorHeight: 28,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  counterText: "",
                  // The global input theme pads every field by 20 horizontally.
                  // In a 45-wide OTP box that leaves ~5px for the glyph, so the
                  // digit and caret were squeezed out of sight. These boxes
                  // centre their own single character instead.
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Colors.white.withOpacity(0.4),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.white),
                  ),
                  fillColor: Colors.white.withOpacity(0.12),
                  filled: true,
                ),
                onChanged: (value) => _onOtpChanged(value, index),
              ),
            );
          }),
        ),
        const SizedBox(height: 48),
        SizedBox(
          width: double.infinity,
          height: 64,
          child: ElevatedButton(
            onPressed: authState.status == AuthStatus.loading
                ? null
                : () {
                    final code = _otpControllers.map((c) => c.text).join();
                    if (code.length == 6) {
                      ref.read(authProvider.notifier).verifyOtp(code);
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF0C312B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: authState.status == AuthStatus.loading
                ? const CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                  )
                : Text(
                    'AUTHENTICATE TOKEN',
                    style: GoogleFonts.gelasio(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 32),
        TextButton(
          onPressed: () => ref
              .read(authProvider.notifier)
              .sendOtp(_phoneController.text, _selectedRole),
          child: Text(
            'RESEND CODE',
            style: GoogleFonts.gelasio(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.white70,
              letterSpacing: 2,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return Opacity(
      opacity: 0.5,
      child: Column(
        children: [
          Text(
            'M4 FAMILY SECURE ACCESS',
            style: GoogleFonts.gelasio(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'V2.4.0 • ENCRYPTED',
            style: GoogleFonts.inter(
              fontSize: 8,
              color: Colors.white,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _PremiumButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isPrimary;
  final Color? iconColor;
  final VoidCallback onTap;

  const _PremiumButton({
    required this.label,
    required this.icon,
    this.isPrimary = false,
    this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: isPrimary ? Colors.white : Colors.black.withOpacity(0.4),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.1)),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isPrimary
                  ? const Color(0xFF0C312B)
                  : (iconColor ?? Colors.white54),
              size: 20,
            ),
            const SizedBox(width: 16),
            Text(
              label,
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isPrimary ? const Color(0xFF0C312B) : Colors.white,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LuxuryInputField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final TextInputType keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  const _LuxuryInputField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    required this.keyboardType,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.gelasio(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: Colors.white70,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          height: 64,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            cursorColor: Colors.white,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: Colors.white.withOpacity(0.62)),
              prefixIcon: Icon(icon, color: Colors.white54, size: 20),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
