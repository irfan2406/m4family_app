import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/privacy_mode_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';

/// Investor settings — parity with web `app/investor/settings/page.tsx`
/// (profile fields name/email/phone + save, notifications /
/// privacy-mode toggles, sign-out-all-devices). Follows M4 conventions.
class InvestorSettingsScreen extends ConsumerStatefulWidget {
  const InvestorSettingsScreen({super.key});

  @override
  ConsumerState<InvestorSettingsScreen> createState() =>
      _InvestorSettingsScreenState();
}

class _InvestorSettingsScreenState
    extends ConsumerState<InvestorSettingsScreen> {
  // Accent for this screen: M4 deep green. Gold is an accent token, not a
  // button/toggle fill - as a primary surface it read as off-brand tan.
  static const _gold = Color(0xFF0C312B);

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  String _email = '';

  bool _notifications = true;
  bool _privacyMode = false;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchUser());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _fetchUser() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apiClient = ref.read(apiClientProvider);
      final res = await apiClient.getCurrentUser();
      final body = res.data;
      Map<String, dynamic>? user;
      if (body is Map && body['status'] == true && body['data'] is Map) {
        user = Map<String, dynamic>.from(body['data'] as Map);
      } else if (body is Map && body['data'] is Map) {
        user = Map<String, dynamic>.from(body['data'] as Map);
      }
      user ??= () {
        final u = ref.read(authProvider).user;
        return u != null ? Map<String, dynamic>.from(u) : <String, dynamic>{};
      }();
      _applyUser(user);

      // Privacy mode is also kept on this device (it masks figures at once and
      // survives a preferences endpoint that can't be read back): start there.
      if (mounted) _privacyMode = ref.read(privacyModeProvider);
      // Load saved preferences (best-effort — defaults apply on failure).
      try {
        final prefRes = await apiClient.getMyPreferences();
        final prefBody = prefRes.data;
        if (prefBody is Map && prefBody['data'] is Map) {
          final prefs = Map<String, dynamic>.from(prefBody['data'] as Map);
          _notifications =
              prefs['pushNotifications'] ??
              prefs['notifications'] ??
              _notifications;
          final serverPrivacy = prefs['privacyMode'];
          if (serverPrivacy is bool && mounted) {
            // The account's saved value wins; keep the device copy in step.
            _privacyMode = serverPrivacy;
            ref.read(privacyModeProvider.notifier).set(serverPrivacy);
          }
        }
      } catch (_) {}
    } catch (_) {
      final u = ref.read(authProvider).user;
      if (u != null) {
        _applyUser(Map<String, dynamic>.from(u));
      } else {
        _error = 'Unable to load your settings. Please try again.';
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyUser(Map<String, dynamic> u) {
    final fn = u['fullName']?.toString().trim();
    final combined = '${u['firstName'] ?? ''} ${u['lastName'] ?? ''}'.trim();
    _nameController.text = (fn != null && fn.isNotEmpty) ? fn : combined;
    _email = u['email']?.toString() ?? '';
    _phoneController.text = u['phone']?.toString() ?? '';
  }

  Future<void> _save() async {
    if (_saving) return;
    final vErr =
        Validators.nameError(_nameController.text, field: 'full name') ??
        Validators.phoneError(_phoneController.text);
    if (vErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(vErr), backgroundColor: const Color(0xFFC65B46)),
      );
      return;
    }
    setState(() => _saving = true);
    final apiClient = ref.read(apiClientProvider);
    bool ok = true;
    try {
      await apiClient.updateMe({
        'fullName': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
      });
    } catch (_) {
      ok = false;
    }
    // Privacy mode applies on this device straight away; the server copy below
    // keeps it with the account.
    ref.read(privacyModeProvider.notifier).set(_privacyMode);
    // A failed preferences save used to be swallowed while the toast still
    // said "updated"; it is now reported.
    bool prefsOk = true;
    try {
      final res = await apiClient.updatePreferences({
        'pushNotifications': _notifications,
        'privacyMode': _privacyMode,
      });
      final body = res.data;
      if (body is Map && body['status'] == false) prefsOk = false;
    } catch (_) {
      prefsOk = false;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok && prefsOk ? _gold : const Color(0xFFC65B46),
        content: Text(
          !ok
              ? 'Could not save changes. Try again.'
              : prefsOk
              ? 'Preferences updated securely'
              : 'Profile saved, but your notification and privacy settings '
                    'could not be saved to your account. Try again.',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            // Green snackbar background -> white text (was invisible).
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Future<void> _signOutAllDevices() async {
    final go = await showM4Dialog<bool>(
      context: context,
      iosAlert: (ctx) => M4IosAlert(
        title: 'Sign out everywhere',
        message: 'Sign out of your investor account on all devices?',
        actions: [
          M4IosAlertAction(
            'Cancel',
            isDefault: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          M4IosAlertAction(
            'Sign out',
            isDestructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
      builder: (ctx) => AlertDialog(
        title: Text(
          'Sign out everywhere',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Sign out of your investor account on all devices?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Sign out',
              style: TextStyle(color: Color(0xFFC65B46)),
            ),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      await ref.read(apiClientProvider).logoutAllSessions();
    } catch (_) {}
    if (!mounted) return;
    await ref.read(authProvider.notifier).logout();
    if (!mounted) return;
    // After logout, go to guest mode, not the login page.
    context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = textPrimary.withValues(alpha: 0.5);

    if (_loading) {
      return Scaffold(
        backgroundColor: bg,
        body: const Center(
          child: CircularProgressIndicator.adaptive(
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0C312B)),
          ),
        ),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          // Edge-to-edge: content runs under the gesture bar so scrolling fills
          // the screen. Trailing padding keeps the last item reachable.
          bottom: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.alertCircle, size: 40, color: muted),
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: _fetchUser,
                    child: Text(
                      'RETRY',
                      style: GoogleFonts.gelasio(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0C312B),
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildHeader(isDark, textPrimary, muted),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionLabel('PERSONAL DETAIL', muted),
                    const SizedBox(height: 16),
                    _field(
                      isDark,
                      textPrimary,
                      muted,
                      label: 'FULL NAME',
                      icon: LucideIcons.user,
                      controller: _nameController,
                      keyboardType: TextInputType.name,
                      inputFormatters: Validators.nameFormatters,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      isDark,
                      textPrimary,
                      muted,
                      label: 'EMAIL ADDRESS',
                      icon: LucideIcons.mail,
                      value: _email.isNotEmpty ? _email : 'no email provided',
                      enabled: false,
                      verified: _email.isNotEmpty,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      isDark,
                      textPrimary,
                      muted,
                      label: 'MOBILE NUMBER',
                      icon: LucideIcons.phone,
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      inputFormatters: Validators.phoneFormatters,
                    ),
                    const SizedBox(height: 28),
                    _sectionLabel('SECURITY & ACCESS', muted),
                    const SizedBox(height: 16),
                    _toggleTile(
                      isDark,
                      textPrimary,
                      muted,
                      icon: LucideIcons.bell,
                      title: 'NOTIFICATIONS',
                      subtitle: 'PORTFOLIO & DEAL ALERTS',
                      value: _notifications,
                      onChanged: (v) => setState(() => _notifications = v),
                    ),
                    const SizedBox(height: 12),
                    _toggleTile(
                      isDark,
                      textPrimary,
                      muted,
                      icon: LucideIcons.shield,
                      title: 'PRIVACY MODE',
                      subtitle: 'MASK SENSITIVE VALUES',
                      value: _privacyMode,
                      onChanged: (v) => setState(() => _privacyMode = v),
                    ),
                    // As on the website's investor settings: change the
                    // password, or deactivate the account.
                    const SizedBox(height: 12),
                    _linkTile(
                      isDark,
                      textPrimary,
                      muted,
                      icon: LucideIcons.keyRound,
                      title: 'CHANGE PASSWORD',
                      subtitle: 'UPDATE YOUR SIGN-IN PASSWORD',
                      onTap: () =>
                          context.push('/investor/profile/change-password'),
                    ),
                    const SizedBox(height: 12),
                    _linkTile(
                      isDark,
                      textPrimary,
                      muted,
                      icon: LucideIcons.userX,
                      title: 'DEACTIVATE ACCOUNT',
                      subtitle: 'CLOSE YOUR M4 FAMILY ACCOUNT',
                      onTap: () =>
                          context.push('/investor/profile/delete-account'),
                    ),
                    const SizedBox(height: 28),
                    _signOutButton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark, Color textPrimary, Color muted) {
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.06,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Material(
            color: textPrimary.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/investor/home');
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: textPrimary.withValues(alpha: 0.08),
                  ),
                ),
                child: Icon(LucideIcons.chevronLeft, size: 20, color: muted),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CONFIGURATION',
                  style: GoogleFonts.gelasio(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),
          _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Color(0xFF0C312B),
                    ),
                  ),
                )
              : Material(
                  color: _gold,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _save,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      child: Text(
                        'SAVE',
                        style: GoogleFonts.gelasio(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          // On the green button, so white (it was the same
                          // green as the button and read as an empty pill).
                          color: Colors.white,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color muted) {
    return Text(
      text,
      style: GoogleFonts.gelasio(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: muted,
        letterSpacing: 2.5,
      ),
    );
  }

  Widget _field(
    bool isDark,
    Color textPrimary,
    Color muted, {
    required String label,
    required IconData icon,
    TextEditingController? controller,
    String? value,
    bool enabled = true,
    bool verified = false,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: isDark ? 0.08 : 0.06,
    );
    final fieldColor = enabled ? textPrimary : muted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.gelasio(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: muted,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(icon, size: 18, color: muted),
              const SizedBox(width: 12),
              Expanded(
                child: controller != null
                    ? TextField(
                        controller: controller,
                        enabled: enabled,
                        keyboardType: keyboardType,
                        inputFormatters: inputFormatters,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: fieldColor,
                        ),
                        decoration: const InputDecoration(
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 16),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          value ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: fieldColor,
                          ),
                        ),
                      ),
              ),
              if (verified) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _gold.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'VERIFIED',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: _gold,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _toggleTile(
    bool isDark,
    Color textPrimary,
    Color muted, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: isDark ? 0.08 : 0.06,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: _gold, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: muted,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeColor: _gold,
            activeTrackColor: _gold.withValues(alpha: 0.4),
          ),
        ],
      ),
    );
  }

  /// A row like the switches above that opens another page.
  Widget _linkTile(
    bool isDark,
    Color textPrimary,
    Color muted, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: isDark ? 0.08 : 0.06,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: _gold, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: muted,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 18, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _signOutButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _signOutAllDevices,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFFC65B46).withValues(alpha: 0.2),
            ),
            color: const Color(0xFFC65B46).withValues(alpha: 0.05),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                LucideIcons.logOut,
                size: 16,
                color: Color(0xFFC65B46),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: Text(
                    'SIGN OUT ON ALL DEVICES',
                    style: GoogleFonts.gelasio(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFC65B46),
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
