import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// Mirrors web `app/investor/login/page.tsx`: premium gold landing → credentials,
/// `POST /api/investor/login`, role must be INVESTOR. Follows [CpLoginScreen] pattern.
class InvestorLoginScreen extends ConsumerStatefulWidget {
  const InvestorLoginScreen({super.key});

  @override
  ConsumerState<InvestorLoginScreen> createState() =>
      _InvestorLoginScreenState();
}

class _InvestorLoginScreenState extends ConsumerState<InvestorLoginScreen> {
  // Surfaces use the M4 cream, never pure white.
  static const _gold = Color(0xFFF4EFE3);
  static const _amber = Color(0xFFF4EFE3);
  static const _deepGreen = Color(0xFF0C312B);

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  int _step = 0; // 0: landing, 1: credentials
  bool _showPassword = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final pw = _passwordController.text;
    if (email.isEmpty || pw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFC65B46),
          content: Text('Please provide your Email and Password'),
        ),
      );
      return;
    }
    final emailErr = Validators.emailError(email);
    if (emailErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFC65B46),
          content: Text(emailErr),
        ),
      );
      return;
    }
    final err = await ref
        .read(authProvider.notifier)
        .loginInvestorWithPassword(email, pw);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: const Color(0xFFC65B46), content: Text(err)),
      );
      return;
    }
    // Logged in with a temporary key: the session is NOT saved — go set a new
    // password first (web parity). A normal login authenticates and the
    // listener below routes to the portal.
    if (ref.read(authProvider).mustChangePassword) {
      context.go('/investor/set-password');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (prev, next) {
      if (next.status == AuthStatus.authenticated) {
        context.go('/home');
      }
    });

    final loading = ref.watch(
      authProvider.select((s) => s.status == AuthStatus.loading),
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0C312B),
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () {
                    if (_step == 1) {
                      // Clear the entered credentials so returning to the
                      // credentials step shows empty fields, not the old text.
                      _emailController.clear();
                      _passwordController.clear();
                      setState(() {
                        _showPassword = false;
                        _step = 0;
                      });
                    } else {
                      context.go('/home');
                    }
                  },
                  icon: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF4EFE3).withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: const Icon(
                      LucideIcons.chevronLeft,
                      color: Colors.white70,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (_step == 0) _buildLanding() else _buildCredentials(loading),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLanding() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 24),
        // Crown badge
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: [
                _amber.withValues(alpha: 0.3),
                _amber.withValues(alpha: 0.08),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: _amber.withValues(alpha: 0.3), width: 2),
          ),
          child: const Icon(LucideIcons.crown, color: _amber, size: 44),
        ),
        const SizedBox(height: 28),
        Text(
          'INVESTOR',
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 38,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFF4EFE3),
            height: 1.0,
            letterSpacing: -1,
          ),
        ),
        Text(
          'PORTAL',
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 38,
            fontWeight: FontWeight.w700,
            color: _gold,
            height: 1.0,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'PREMIUM ACCESS • ELITE DASHBOARD',
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Colors.white70,
            letterSpacing: 3,
          ),
        ),
        const SizedBox(height: 28),
        const Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            _FeaturePill(icon: LucideIcons.shield, label: 'SECURE'),
            _FeaturePill(icon: LucideIcons.sparkles, label: 'ANALYTICS'),
            _FeaturePill(icon: LucideIcons.fingerprint, label: 'REAL-TIME'),
            _FeaturePill(icon: LucideIcons.crown, label: 'PREMIUM'),
          ],
        ),
        const SizedBox(height: 36),
        SizedBox(
          height: 64,
          child: FilledButton(
            onPressed: () => setState(() => _step = 1),
            style: FilledButton.styleFrom(
              backgroundColor: _amber,
              foregroundColor: _deepGreen,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ACCESS INVESTOR HUB',
                      style: GoogleFonts.gelasio(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _deepGreen.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(LucideIcons.arrowRight, size: 18),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.shield,
              size: 14,
              color: _amber.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  'INSTITUTIONAL GRADE SECURITY',
                  style: GoogleFonts.gelasio(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                    letterSpacing: 2.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCredentials(bool loading) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  colors: [
                    _amber.withValues(alpha: 0.3),
                    _amber.withValues(alpha: 0.08),
                  ],
                ),
                border: Border.all(color: _amber.withValues(alpha: 0.3)),
              ),
              child: const Icon(LucideIcons.briefcase, color: _amber, size: 26),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'INVESTOR',
                    style: GoogleFonts.gelasio(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFF4EFE3),
                      height: 1.0,
                    ),
                  ),
                  Text(
                    'CREDENTIALS',
                    style: GoogleFonts.gelasio(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _gold,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'SECURE INSTITUTIONAL ACCESS GATEWAY',
          style: GoogleFonts.gelasio(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white70,
            letterSpacing: 2.5,
          ),
        ),
        const SizedBox(height: 36),
        _Field(
          label: 'REGISTERED EMAIL',
          controller: _emailController,
          icon: LucideIcons.mail,
          hint: 'Enter Email Address',
          keyboardType: TextInputType.emailAddress,
          inputFormatters: Validators.emailFormatters,
          showWhole: true,
        ),
        const SizedBox(height: 24),
        _Field(
          label: 'SECURE PASSWORD',
          controller: _passwordController,
          icon: LucideIcons.lock,
          hint: 'Enter Password',
          obscure: !_showPassword,
          suffix: IconButton(
            onPressed: () => setState(() => _showPassword = !_showPassword),
            icon: Icon(
              _showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
              color: Colors.white54,
              size: 18,
            ),
          ),
        ),
        const SizedBox(height: 32),
        SizedBox(
          height: 64,
          child: FilledButton(
            onPressed: loading ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _amber,
              foregroundColor: _deepGreen,
              // Off while waiting: the default off colours disappear on this
              // page's green.
              disabledBackgroundColor: _amber,
              disabledForegroundColor: _deepGreen,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: loading
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(_deepGreen),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'AUTHENTICATING',
                        style: GoogleFonts.gelasio(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'LOGIN',
                        style: GoogleFonts.gelasio(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          letterSpacing: 1.5,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: _deepGreen.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.arrowRight, size: 18),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: Text(
            'INVESTOR PORTAL v3.0\nPOWERED BY M4 FAMILY CAPITAL',
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.white70,
              letterSpacing: 2,
              height: 1.6,
            ),
          ),
        ),
      ],
    );
  }
}

class _FeaturePill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _FeaturePill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 8),
          Text(
            label,
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: const Color(0xFFF4EFE3),
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final IconData icon;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? suffix;

  /// Keeps as much of the text in view as one line can: it shrinks to fit the
  /// box. Text too long even for that scrolls inside the box (it used to wrap
  /// onto a second line), and shows from its start again once you leave the
  /// box. Not for a password.
  final bool showWhole;

  const _Field({
    required this.label,
    required this.controller,
    required this.icon,
    this.hint,
    this.obscure = false,
    this.keyboardType,
    this.inputFormatters,
    this.suffix,
    this.showWhole = false,
  });

  static const _textStyle = TextStyle(
    color: Color(0xFFF4EFE3),
    fontWeight: FontWeight.w600,
  );

  static const _minFontSize = 13.0;

  /// The box's width that is not text: the icon (52) and end padding (24), plus
  /// the room the cursor takes (3).
  static const _nonTextWidth = 79.0;

  /// The largest size, from [base] down to [_minFontSize], at which [text] fits
  /// on one line of a [width] wide box.
  static double _fitSize(
    BuildContext context,
    String text,
    TextStyle base,
    double width,
  ) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var size = base.fontSize!;
    while (size > _minFontSize) {
      painter
        ..text = TextSpan(
          text: text,
          style: base.copyWith(fontSize: size),
        )
        ..layout();
      if (painter.width <= width - _nonTextWidth) break;
      size -= 0.5;
    }
    painter.dispose();
    return size;
  }

  Widget _buildWholeTextInput(BuildContext context) {
    // The style a TextField lays its text out in.
    final base = Theme.of(context).textTheme.bodyLarge!.merge(_textStyle);
    return _StartInViewWhenLeft(
      builder: (focusNode, scrollController) => LayoutBuilder(
        builder: (context, box) => ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => _buildInput(
            style: _textStyle.copyWith(
              fontSize: _fitSize(context, value.text, base, box.maxWidth),
            ),
            // The line keeps its full height, so the box never changes size
            // while the text shrinks.
            strutStyle: StrutStyle.fromTextStyle(base, forceStrutHeight: true),
            focusNode: focusNode,
            scrollController: scrollController,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.gelasio(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Colors.white70,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 8),
        if (showWhole) _buildWholeTextInput(context) else _buildInput(),
      ],
    );
  }

  Widget _buildInput({
    TextStyle style = _textStyle,
    StrutStyle? strutStyle,
    FocusNode? focusNode,
    ScrollController? scrollController,
  }) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      scrollController: scrollController,
      obscureText: obscure,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      // Field sits on a black background — force a visible amber cursor
      // (default cursor inherits the light-theme primary and is invisible).
      cursorColor: Colors.white,
      cursorWidth: 2,
      cursorRadius: const Radius.circular(2),
      style: style,
      strutStyle: strutStyle,
      // Always one line (the password too).
      maxLines: 1,
      decoration: InputDecoration(
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
        prefixIcon: Icon(icon, color: Colors.white54),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: const Color(0xFFF4EFE3),
            width: 1.2,
          ),
        ),
      ),
    );
  }
}

/// Owns the email box's focus and scroll position so that, once you leave the
/// box, a long email shows from its start again: a one-line box otherwise
/// stays scrolled to wherever the cursor was, hiding the start.
class _StartInViewWhenLeft extends StatefulWidget {
  const _StartInViewWhenLeft({required this.builder});

  final Widget Function(FocusNode focusNode, ScrollController scrollController)
  builder;

  @override
  State<_StartInViewWhenLeft> createState() => _StartInViewWhenLeftState();
}

class _StartInViewWhenLeftState extends State<_StartInViewWhenLeft> {
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus) return;
    // After the box has handled losing focus, which can scroll it itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focusNode.hasFocus && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_focusNode, _scrollController);
}
