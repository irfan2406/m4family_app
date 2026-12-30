import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/platform/m4_platform.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/widgets/flat_locked_dialog.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';

/// What sending the Custom Views selections came to.
class CustomViewsSaveResult {
  /// Saved. [note] is the server's word on further changes, such as "You can
  /// change them 2 more times.".
  const CustomViewsSaveResult.saved({this.note}) : saved = true, message = null;

  /// Not saved. [message] says why, in the server's own words where it gave
  /// any.
  const CustomViewsSaveResult.failed(String this.message)
    : saved = false,
      note = null;

  final bool saved;
  final String? note;
  final String? message;
}

const _confirmTitle = 'Confirm Your Selections?';
const _confirmMessage =
    'Please check your choices once more. Once confirmed, they are sent to '
    'M4 Family for approval.';
const _savingTitle = 'Saving Your Selections';
const _savingMessage = 'This takes a moment. Please keep the app open.';
const _savedTitle = 'Selections Saved';
// The website's words once a design is saved.
const _savedMessage =
    'Your design profile has been securely archived and verified.';
const _notSavedTitle = 'Selections Not Saved';
const _notSavedFallback = 'Failed to save selections.';
const _noMaterialsTitle = 'No Materials Selected';
// The website's words when nothing was chosen.
const _noMaterialsMessage = 'Please select at least one material option first.';

/// Asks to confirm the selections for the flat in [details] (label, value),
/// then sends them with [save] and shows how it went.
///
/// Android: one popup that goes from the question to "Saving" to the result,
/// so nothing flashes between popups. iOS: the native alerts, the question
/// and then the result, with SAVING… on the page's own button between them.
///
/// Returns true once the selections are saved, however the last popup was
/// closed; false when the user went back or the save failed.
Future<bool> confirmAndSaveSelections(
  BuildContext context, {
  required List<(String, String)> details,
  required Future<CustomViewsSaveResult> Function() save,
}) async {
  if (M4Platform.isIOS) {
    return _confirmAndSaveIos(context, details: details, save: save);
  }
  CustomViewsSaveResult? result;
  await showM4Dialog<void>(
    context: context,
    // It opens over the button that was tapped: the rest of a quick burst of
    // taps must not answer it, or close it, before it can be read.
    builder: (_) => IgnoreTapBurst(
      child: _ConfirmSelectionsDialog(
        details: details,
        save: () async => result = await save(),
      ),
    ),
  );
  return result?.saved ?? false;
}

Future<bool> _confirmAndSaveIos(
  BuildContext context, {
  required List<(String, String)> details,
  required Future<CustomViewsSaveResult> Function() save,
}) async {
  Widget question(BuildContext dialogContext) => IgnoreTapBurst(
    child: M4IosAlert(
      title: _confirmTitle,
      message: [
        _confirmMessage,
        [for (final (label, value) in details) '$label: $value'].join('\n'),
      ].join('\n\n'),
      actions: [
        M4IosAlertAction(
          'Back',
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        M4IosAlertAction(
          'Confirm',
          isDefault: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    ),
  );
  final confirmed = await showM4Dialog<bool>(
    context: context,
    builder: question,
    iosAlert: question,
  );
  if (confirmed != true || !context.mounted) return false;
  final result = await _saveSafely(save);
  if (!context.mounted) return result.saved;
  Widget answer(BuildContext dialogContext) => M4IosAlert(
    title: result.saved ? _savedTitle : _notSavedTitle,
    message: result.saved
        ? [_savedMessage, if (result.note != null) result.note!].join('\n\n')
        : result.message ?? _notSavedFallback,
    actions: [
      M4IosAlertAction(
        'OK',
        isDefault: true,
        onPressed: () => Navigator.of(dialogContext).pop(),
      ),
    ],
  );
  await showM4Dialog<void>(context: context, builder: answer, iosAlert: answer);
  return result.saved;
}

/// [save], with anything it throws turned into a refusal, so no popup can be
/// left waiting for an answer that never comes.
Future<CustomViewsSaveResult> _saveSafely(
  Future<CustomViewsSaveResult> Function() save,
) async {
  try {
    return await save();
  } catch (_) {
    return const CustomViewsSaveResult.failed(_notSavedFallback);
  }
}

/// Says that no material is chosen yet: as on the website, nothing is sent
/// without at least one.
Future<void> showNoMaterialsSelectedDialog(BuildContext context) =>
    showM4Dialog<void>(
      context: context,
      builder: (dialogContext) => IgnoreTapBurst(
        child: _PopupFrame(
          child: _PopupBody(
            icon: LucideIcons.layers,
            title: _noMaterialsTitle,
            message: _noMaterialsMessage,
            buttons: [
              _PopupButton(
                'OK',
                filled: true,
                onTap: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
        ),
      ),
      iosAlert: (dialogContext) => IgnoreTapBurst(
        child: M4IosAlert(
          title: _noMaterialsTitle,
          message: _noMaterialsMessage,
          actions: [
            M4IosAlertAction(
              'OK',
              isDefault: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ],
        ),
      ),
    );

enum _Stage { confirm, saving, saved, failed }

/// The question, then "Saving", then the result, in one popup.
class _ConfirmSelectionsDialog extends StatefulWidget {
  const _ConfirmSelectionsDialog({required this.details, required this.save});

  final List<(String, String)> details;
  final Future<CustomViewsSaveResult> Function() save;

  @override
  State<_ConfirmSelectionsDialog> createState() =>
      _ConfirmSelectionsDialogState();
}

class _ConfirmSelectionsDialogState extends State<_ConfirmSelectionsDialog> {
  _Stage _stage = _Stage.confirm;
  CustomViewsSaveResult? _result;

  Future<void> _confirm() async {
    if (_stage != _Stage.confirm) return;
    setState(() => _stage = _Stage.saving);
    final result = await _saveSafely(widget.save);
    if (!mounted) return;
    setState(() {
      _result = result;
      _stage = result.saved ? _Stage.saved : _Stage.failed;
    });
  }

  void _close() {
    // The question's BACK can still be pressed while it fades out: once the
    // selections are on their way, the popup stays for the answer.
    if (_stage == _Stage.saving) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_stage) {
      _Stage.confirm => _PopupBody(
        key: const ValueKey(_Stage.confirm),
        icon: LucideIcons.clipboardCheck,
        title: _confirmTitle,
        message: _confirmMessage,
        details: widget.details,
        buttons: [
          _PopupButton('YES, CONFIRM', filled: true, onTap: _confirm),
          _PopupButton('BACK', onTap: _close),
        ],
      ),
      _Stage.saving => const _PopupBody(
        key: ValueKey(_Stage.saving),
        busy: true,
        title: _savingTitle,
        message: _savingMessage,
      ),
      _Stage.saved || _Stage.failed => _ResultBody(
        key: ValueKey(_stage),
        result: _result!,
        onOk: _close,
      ),
    };
    return PopScope(
      // While saving, the popup stays: the answer is on its way.
      canPop: _stage != _Stage.saving,
      child: _PopupFrame(
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            // Only the new content sizes the card, so it resizes while the
            // old content fades, not after it.
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [
                for (final child in previous)
                  Positioned(top: 0, left: 0, right: 0, child: child),
                ?current,
              ],
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

class _ResultBody extends StatelessWidget {
  const _ResultBody({super.key, required this.result, required this.onOk});

  final CustomViewsSaveResult result;
  final VoidCallback onOk;

  @override
  Widget build(BuildContext context) {
    final ok = _PopupButton('OK', filled: true, onTap: onOk);
    if (result.saved) {
      return _PopupBody(
        icon: LucideIcons.check,
        eyebrow: 'CONFIRMED',
        title: _savedTitle,
        message: _savedMessage,
        note: result.note,
        buttons: [ok],
      );
    }
    return _PopupBody(
      icon: LucideIcons.alertCircle,
      warning: true,
      title: _notSavedTitle,
      message: result.message ?? _notSavedFallback,
      buttons: [ok],
    );
  }
}

const _green = Color(0xFF0C312B);
const _cream = Color(0xFFF4EFE3);
const _coral = Color(0xFFC65B46);
const _navy = Color(0xFF141B3A);

/// The card the popups share: the same as the "Revision Limit Reached" one.
class _PopupFrame extends StatelessWidget {
  const _PopupFrame({required this.child});

  final Widget child;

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
          child: child,
        ),
      ),
    );
  }
}

class _PopupButton {
  const _PopupButton(this.label, {required this.onTap, this.filled = false});

  final String label;
  final VoidCallback onTap;
  final bool filled;
}

class _PopupBody extends StatelessWidget {
  const _PopupBody({
    super.key,
    this.icon,
    this.busy = false,
    this.warning = false,
    this.eyebrow,
    required this.title,
    required this.message,
    this.note,
    this.details = const [],
    this.buttons = const [],
  });

  final IconData? icon;

  /// A spinner in place of the icon.
  final bool busy;

  /// Coral, for a refusal; brand green otherwise.
  final bool warning;
  final String? eyebrow;
  final String title;
  final String message;

  /// A line set apart under the message.
  final String? note;
  final List<(String, String)> details;
  final List<_PopupButton> buttons;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : _green;
    final tone = warning ? _coral : M4Theme.loaderGreen(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: tone.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: busy
              ? SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(tone),
                  ),
                )
              : Icon(icon, color: tone, size: 24),
        ),
        const SizedBox(height: 16),
        if (eyebrow != null) ...[
          Text(
            eyebrow!,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
              color: tone,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 13,
            height: 1.5,
            color: ink.withValues(alpha: 0.72),
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tone.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tone.withValues(alpha: 0.2)),
            ),
            child: Text(
              note!,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ],
        if (details.isNotEmpty) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: ink.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ink.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: [
                for (final (label, value) in details) _row(label, value, ink),
              ],
            ),
          ),
        ],
        for (final (i, button) in buttons.indexed) ...[
          SizedBox(height: i == 0 ? 24 : 10),
          _button(button, isDark: isDark, ink: ink),
        ],
      ],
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

  Widget _button(
    _PopupButton button, {
    required bool isDark,
    required Color ink,
  }) {
    final fill = button.filled
        ? (isDark ? _cream : _green)
        : Colors.transparent;
    final text = button.filled ? (isDark ? _green : _cream) : ink;
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: button.filled
            ? BorderSide.none
            : BorderSide(color: ink.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: button.onTap,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          alignment: Alignment.center,
          child: Text(
            button.label,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: text,
            ),
          ),
        ),
      ),
    );
  }
}
