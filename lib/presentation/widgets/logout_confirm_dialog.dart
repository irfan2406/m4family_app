import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/flat_locked_dialog.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';

const _title = 'Log Out?';
const _message =
    'Are you sure you want to log out? You can sign in again at any time.';

const _green = Color(0xFF0C312B);
const _cream = Color(0xFFF4EFE3);
const _coral = Color(0xFFC65B46);
const _navy = Color(0xFF141B3A);

/// Asks before logging out, so a single stray tap on LOG OUT can't sign the
/// user out. True only when they chose YES, LOG OUT; BACK, a tap outside or
/// the phone's Back button all keep them signed in.
Future<bool> confirmLogout(BuildContext context) async {
  final confirmed = await showM4Dialog<bool>(
    context: context,
    iosAlert: (dialogContext) => IgnoreTapBurst(
      child: M4IosAlert(
        title: 'Log Out',
        message: _message,
        actions: [
          M4IosAlertAction(
            'Cancel',
            isDefault: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          M4IosAlertAction(
            'Log Out',
            isDestructive: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    ),
    builder: (dialogContext) =>
        const IgnoreTapBurst(child: _LogoutConfirmDialog()),
  );
  return confirmed == true;
}

class _LogoutConfirmDialog extends StatelessWidget {
  const _LogoutConfirmDialog();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : _green;
    return Dialog(
      backgroundColor: isDark ? _navy : _cream,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: ink.withValues(alpha: 0.08)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _coral.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(LucideIcons.logOut, color: _coral, size: 24),
              ),
              const SizedBox(height: 16),
              Text(
                _title,
                textAlign: TextAlign.center,
                style: GoogleFonts.gelasio(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _message,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  height: 1.5,
                  color: ink.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(height: 24),
              _button(
                context,
                label: 'YES, LOG OUT',
                filled: true,
                ink: ink,
                onTap: () => Navigator.of(context).pop(true),
              ),
              const SizedBox(height: 10),
              _button(
                context,
                label: 'BACK',
                filled: false,
                ink: ink,
                onTap: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context, {
    required String label,
    required bool filled,
    required Color ink,
    required VoidCallback onTap,
  }) {
    final style = GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.2,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const size = Size.fromHeight(48);
    return SizedBox(
      width: double.infinity,
      child: filled
          ? FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: _coral,
                foregroundColor: Colors.white,
                minimumSize: size,
                shape: shape,
                textStyle: style,
              ),
              child: Text(label),
            )
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: ink,
                minimumSize: size,
                shape: shape,
                side: BorderSide(color: ink.withValues(alpha: 0.2)),
                textStyle: style,
              ),
              child: Text(label),
            ),
    );
  }
}
