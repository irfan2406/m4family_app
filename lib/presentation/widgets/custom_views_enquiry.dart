import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/top_toast.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Custom Views page button (Admin Panel customization_cta_text /
/// customization_cta_link) and the enquiry form behind it, as on the
/// website's guest Custom Views page.

/// The website, for a cta link that is one of its own pages ("/…").
const String _kWebsite = 'https://mym4family.com';

/// The website's rule: an empty link, or the Custom Views page itself
/// ("/custom-views", also under /guest, /investor or /cp), opens the
/// enquiry form.
bool ctaOpensEnquiry(String link) {
  final l = link.trim();
  return l.isEmpty ||
      RegExp(
        r'^/?((guest|investor|cp)/)?custom-views/?$',
        caseSensitive: false,
      ).hasMatch(l);
}

/// Where any other cta link goes: a full address as it is, one of the
/// website's own pages ("/…") on the website, and a bare address
/// ("www.…") over https.
Uri? ctaLinkUri(String link) {
  final l = link.trim();
  if (l.isEmpty) return null;
  if (l.startsWith('/')) return Uri.tryParse('$_kWebsite$l');
  final uri = Uri.tryParse(l);
  if (uri != null && uri.hasScheme) return uri;
  return Uri.tryParse('https://$l');
}

/// The button's action: the enquiry form, or the admin's other link.
Future<void> openCustomViewsCta(BuildContext context, String link) async {
  if (ctaOpensEnquiry(link)) return showCustomViewsEnquiry(context);
  final uri = ctaLinkUri(link);
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    showTopToast(context, 'Could not open the link. Please try again.');
  }
}

/// The enquiry form (name, phone, optional email), sent to POST /api/leads.
Future<void> showCustomViewsEnquiry(BuildContext context) => showM4Dialog(
  context: context,
  barrierColor: Colors.black.withValues(alpha: 0.6),
  builder: (context) => const CustomViewsEnquiryDialog(),
);

/// The page button: dark pill with the admin's text and an arrow.
class CustomViewsCtaButton extends StatelessWidget {
  const CustomViewsCtaButton({
    super.key,
    required this.text,
    required this.onTap,
  });

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    final paper = isDark ? Colors.black : const Color(0xFFF4EFE3);
    return Semantics(
      button: true,
      child: Material(
        color: ink,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      color: paper,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(LucideIcons.arrowRight, size: 16, color: paper),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The form itself. Same look as the About page's Custom Views enquiry; the
/// texts and checks are the website's.
class CustomViewsEnquiryDialog extends ConsumerStatefulWidget {
  const CustomViewsEnquiryDialog({super.key});

  @override
  ConsumerState<CustomViewsEnquiryDialog> createState() =>
      _CustomViewsEnquiryDialogState();
}

class _CustomViewsEnquiryDialogState
    extends ConsumerState<CustomViewsEnquiryDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    // Website: name and phone are required, email is optional.
    final problem = name.isEmpty || phone.isEmpty
        ? 'Name and Phone are required for consultation.'
        : Validators.nameError(name, field: 'name') ??
              Validators.phoneError(phone) ??
              (email.isEmpty ? null : Validators.emailError(email));
    if (problem != null) {
      // Above the popup, not behind it.
      showTopToast(context, problem);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).submitLead({
        'name': name,
        'phone': phone,
        'email': email,
        // Backend: files it under Custom Views and shows the admin where it
        // was sent from (the About page sends the same two values).
        'interest': 'Custom Views',
        'source': 'App - Custom Views',
        'message':
            'Requested an interior design consultation from the Custom '
            'Views page.',
      });
      final body = res.data;
      if (body is Map && body['status'] == false) {
        final msg = (body['message'] ?? '').toString().trim();
        throw _Refused(msg.isEmpty ? 'Failed to submit request.' : msg);
      }
      if (!mounted) return;
      // Raised before the pop so it shows above the popup either way.
      showTopToast(
        context,
        'Consultation request received! We will contact you soon.',
        success: true,
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is _Refused
            ? e.message
            : friendlyApiError(e, fallback: 'Failed to submit request.');
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    final paper = isDark ? Colors.black : const Color(0xFFF4EFE3);
    // A centred floating card with margins on every edge (website parity).
    return Dialog(
      backgroundColor: isDark
          ? const Color(0xFF141B3A)
          : const Color(0xFFF4EFE3),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ENQUIRE PERSONALISATION',
                        style: GoogleFonts.inter(
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF155A4F),
                          fontWeight: FontWeight.w600,
                          fontSize: 17,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(LucideIcons.x, color: ink, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Leave your details and our elite design team will contact '
                  'you for a private walkthrough.',
                  style: GoogleFonts.inter(
                    color: isDark
                        ? Colors.white54
                        : const Color(0xFF163A2C).withValues(alpha: 0.78),
                    fontSize: 12,
                    height: 1.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 32),
                _label(context, 'FULL NAME'),
                _field(
                  context,
                  _name,
                  'Your Name',
                  keyboardType: TextInputType.name,
                  capitalization: TextCapitalization.words,
                  inputFormatters: Validators.nameFormatters,
                ),
                const SizedBox(height: 20),
                _label(context, 'PHONE NUMBER'),
                _field(
                  context,
                  _phone,
                  'Mobile Number',
                  keyboardType: TextInputType.phone,
                  inputFormatters: Validators.phoneFormatters,
                ),
                const SizedBox(height: 20),
                _label(context, 'EMAIL ADDRESS (OPTIONAL)'),
                _field(
                  context,
                  _email,
                  'Email Address',
                  keyboardType: TextInputType.emailAddress,
                  inputFormatters: Validators.emailFormatters,
                  last: true,
                ),
                const SizedBox(height: 40),
                if (_error != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFC65B46).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFC65B46).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.alertCircle,
                          color: Color(0xFFC65B46),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: GoogleFonts.inter(
                              color: const Color(0xFFC65B46),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 60,
                  child: ElevatedButton(
                    onPressed: _sending ? null : _send,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: paper,
                      // Stays the same colour while sending (a disabled
                      // button would turn pale and seem to vanish).
                      disabledBackgroundColor: ink,
                      disabledForegroundColor: paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: _sending
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(paper),
                            ),
                          )
                        : Text(
                            'SEND REQUEST',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w400,
                              fontSize: 12,
                              letterSpacing: 2,
                            ),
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

  Widget _label(BuildContext context, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text,
        style: GoogleFonts.inter(
          color: isDark ? Colors.white54 : const Color(0xFF163A2C),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context,
    TextEditingController controller,
    String hint, {
    TextInputType? keyboardType,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    bool last = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFD4CFBC);
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: capitalization,
      inputFormatters: inputFormatters,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _send() : null,
      style: GoogleFonts.inter(
        color: isDark ? Colors.white : const Color(0xFF163A2C),
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(
          color: isDark
              ? Colors.white38
              : const Color(0xFF163A2C).withValues(alpha: 0.5),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        filled: true,
        fillColor: fill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF163A2C)),
        ),
      ),
    );
  }
}

/// The server answered but refused (status false), with its reason.
class _Refused implements Exception {
  const _Refused(this.message);
  final String message;
}
