import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';

/// Marks a navigator whose popup is open, so quick repeated taps on the button
/// behind it open one popup, not several.
final Expando<bool> _open = Expando<bool>();

/// Explains why [unit]'s Custom Views selections cannot be changed.
/// [limits] are the admin's; [message] is the server's answer to want-change
/// (or the website's words) when no change is left.
/// [onViewHistory] adds a button that leads to the selections already sent.
Future<void> showFlatLockedDialog(
  BuildContext context, {
  required Map unit,
  required AllottedUnitLock lock,
  CustomViewsLimits limits = const CustomViewsLimits(),
  String? message,
  VoidCallback? onViewHistory,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (_open[navigator] == true) return;
  _open[navigator] = true;
  try {
    final copy = _LockCopy.of(unit, lock, limits, message);
    final viewHistory = await showM4Dialog<bool>(
      context: context,
      iosAlert: (dialogContext) => IgnoreTapBurst(
        child: M4IosAlert(
          title: copy.title,
          message: [
            copy.message,
            [
              for (final (label, value) in copy.rows) '$label: $value',
            ].join('\n'),
          ].join('\n\n'),
          actions: [
            if (onViewHistory != null)
              M4IosAlertAction(
                'View History',
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
            M4IosAlertAction(
              'OK',
              isDefault: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
          ],
        ),
      ),
      builder: (dialogContext) => IgnoreTapBurst(
        child: _FlatLockedDialog(
          copy: copy,
          showHistoryButton: onViewHistory != null,
        ),
      ),
    );
    if (viewHistory == true) onViewHistory?.call();
  } finally {
    _open[navigator] = null;
  }
}

/// Ignores taps until none has come for half a second. The popup opens over the
/// button that was tapped, so the rest of a quick burst of taps would otherwise
/// press the popup's own buttons, or close it, before it could be read.
class IgnoreTapBurst extends StatefulWidget {
  const IgnoreTapBurst({super.key, required this.child});

  final Widget child;

  @override
  State<IgnoreTapBurst> createState() => _IgnoreTapBurstState();
}

class _IgnoreTapBurstState extends State<IgnoreTapBurst> {
  bool _ignoring = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _wait() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _ignoring = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    // PopScope covers a tap outside the popup.
    return PopScope(
      canPop: !_ignoring,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _wait();
      },
      child: Listener(
        onPointerDown: (_) {
          if (_ignoring) _wait();
        },
        child: AbsorbPointer(absorbing: _ignoring, child: widget.child),
      ),
    );
  }
}

class _LockCopy {
  const _LockCopy(this.icon, this.title, this.message, this.rows);

  factory _LockCopy.of(
    Map unit,
    AllottedUnitLock lock,
    CustomViewsLimits limits,
    String? serverMessage,
  ) {
    String? text(String key) {
      final value = unit[key]?.toString().trim() ?? '';
      return value.isEmpty || value.toUpperCase() == 'N/A' ? null : value;
    }

    final allotted = DateTime.tryParse(text('allotmentDate') ?? '')?.toLocal();
    final date = DateFormat('d MMM yyyy');
    final limit = submissionsAllowed(unit, limits);
    final days = limits.windowDays;

    final (icon, title, message) = switch (lock) {
      AllottedUnitLock.revisionsUsed => (
        LucideIcons.lock,
        'Revision Limit Reached',
        serverMessage ?? noChangesLeftMessage(limit),
      ),
      AllottedUnitLock.windowExpired => (
        LucideIcons.calendarX,
        'Modification Period Ended',
        serverMessage ??
            'Selections can be changed for $days days after the flat is '
                'allotted. That period has ended, so they can no longer be '
                'changed in the app. If you need help, please contact M4 '
                'Support.',
      ),
      AllottedUnitLock.unavailable => (
        LucideIcons.alertCircle,
        'Flat Not Available',
        'This flat cannot be opened right now. Please contact M4 Support.',
      ),
    };
    return _LockCopy(icon, title, message, [
      if (text('projectName') case final name?) ('Property', name),
      if (text('unitNumber') case final number?) ('Unit No.', number),
      if (text('config') case final config?) ('Config', config),
      if (lock == AllottedUnitLock.revisionsUsed)
        ('Revisions used', '${submissionsUsed(unit)} of $limit'),
      // The app does not work out an end date: an admin can allow a change
      // after the days.
      if (lock == AllottedUnitLock.windowExpired && allotted != null)
        ('Allotted on', date.format(allotted)),
    ]);
  }

  final IconData icon;
  final String title;
  final String message;
  final List<(String, String)> rows;
}

class _FlatLockedDialog extends StatelessWidget {
  const _FlatLockedDialog({
    required this.copy,
    required this.showHistoryButton,
  });

  final _LockCopy copy;
  final bool showHistoryButton;

  static const _green = Color(0xFF0C312B);
  static const _cream = Color(0xFFF4EFE3);
  static const _coral = Color(0xFFC65B46);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : _green;

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF141B3A) : _cream,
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
                child: Icon(copy.icon, color: _coral, size: 24),
              ),
              const SizedBox(height: 16),
              Text(
                copy.title,
                textAlign: TextAlign.center,
                style: GoogleFonts.gelasio(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                copy.message,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  height: 1.5,
                  color: ink.withValues(alpha: 0.72),
                ),
              ),
              if (copy.rows.isNotEmpty) ...[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ink.withValues(alpha: 0.08)),
                  ),
                  child: Column(
                    children: [
                      for (final (label, value) in copy.rows)
                        _row(label, value, ink),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              _button(
                label: 'OK, GOT IT',
                fill: isDark ? _cream : _green,
                ink: isDark ? _green : _cream,
                onTap: () => Navigator.of(context).pop(false),
              ),
              if (showHistoryButton) ...[
                const SizedBox(height: 10),
                _button(
                  label: 'VIEW HISTORY',
                  fill: Colors.transparent,
                  ink: ink,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color ink) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 8),
    // A value that does not fit beside its label goes under it.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 16,
      runSpacing: 2,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            color: ink.withValues(alpha: 0.68),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
      ],
    ),
  );

  Widget _button({
    required String label,
    required Color fill,
    required Color ink,
    required VoidCallback onTap,
  }) => Material(
    color: fill,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: fill == Colors.transparent
          ? BorderSide(color: ink.withValues(alpha: 0.2))
          : BorderSide.none,
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        alignment: Alignment.center,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
            color: ink,
          ),
        ),
      ),
    ),
  );
}
