import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';
import 'package:m4_mobile/presentation/widgets/profile_photo_actions.dart';

/// Investor profile details — parity with web `app/investor/profile/details/page.tsx`.
/// Edit mode for name, email, phone, address, bio + avatar upload (camera button).
/// Saves to `/auth/me`. Follows M4 conventions.
class InvestorProfileDetailsScreen extends ConsumerStatefulWidget {
  const InvestorProfileDetailsScreen({super.key});

  @override
  ConsumerState<InvestorProfileDetailsScreen> createState() =>
      _InvestorProfileDetailsScreenState();
}

class _InvestorProfileDetailsScreenState
    extends ConsumerState<InvestorProfileDetailsScreen> {
  // The ink green the rest of the app uses. This screen was the last one
  // still on the gold accent; its CP twin already draws these same fifteen
  // places in this colour.
  static const _ink = Color(0xFF0C312B);

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _bio = TextEditingController();
  String _dob = ''; // yyyy-MM-dd

  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
  bool _uploadingAvatar = false;
  String? _avatarUrl;

  // Snapshot for cancel.
  String _snapName = '';
  String _snapEmail = '';
  String _snapPhone = '';
  String _snapAddress = '';
  String _snapBio = '';
  String _snapDob = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _address.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _applyUser(Map<String, dynamic> u) {
    final fn = u['fullName']?.toString().trim();
    final first = u['firstName']?.toString() ?? '';
    final last = u['lastName']?.toString() ?? '';
    final combined = '$first $last'.trim();
    _name.text = (fn != null && fn.isNotEmpty) ? fn : combined;
    _email.text = u['email']?.toString() ?? '';
    _phone.text = u['phone']?.toString() ?? '';
    _address.text = u['address']?.toString() ?? '';
    _bio.text = u['bio']?.toString() ?? '';
    _dob = u['dob']?.toString() ?? '';
    final av = u['avatarUrl'] ?? u['avatar'];
    _avatarUrl = av?.toString();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).getCurrentUser();
      final body = res.data;
      Map<String, dynamic>? u;
      if (body is Map && body['data'] is Map) {
        u = Map<String, dynamic>.from(body['data'] as Map);
      }
      u ??= ref.read(authProvider).user;
      if (u != null) _applyUser(u);
    } catch (e) {
      debugPrint('Investor profile details load: $e');
      final u = ref.read(authProvider).user;
      if (u != null) _applyUser(u);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _enterEdit() {
    _snapName = _name.text;
    _snapEmail = _email.text;
    _snapPhone = _phone.text;
    _snapAddress = _address.text;
    _snapBio = _bio.text;
    _snapDob = _dob;
    setState(() => _editing = true);
  }

  void _cancelEdit() {
    _name.text = _snapName;
    _email.text = _snapEmail;
    _phone.text = _snapPhone;
    _address.text = _snapAddress;
    _bio.text = _snapBio;
    _dob = _snapDob;
    setState(() => _editing = false);
  }

  Future<void> _save() async {
    final vErr =
        Validators.nameError(_name.text, field: 'full name') ??
        Validators.phoneError(_phone.text);
    if (vErr != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(vErr), backgroundColor: Colors.red.shade700),
        );
      }
      return;
    }
    setState(() => _saving = true);
    try {
      final trimmed = _name.text.trim();
      String firstName = trimmed;
      String lastName = '';
      final sp = trimmed.indexOf(' ');
      if (sp > 0) {
        firstName = trimmed.substring(0, sp).trim();
        lastName = trimmed.substring(sp + 1).trim();
      }
      final res = await ref.read(apiClientProvider).updateMe({
        'firstName': firstName,
        if (lastName.isNotEmpty) 'lastName': lastName,
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'bio': _bio.text.trim(),
        if (_dob.isNotEmpty) 'dob': _dob,
      });
      if (!mounted) return;
      final ok = res.data is Map && (res.data as Map)['status'] == true;
      if (ok) {
        await ref.read(authProvider.notifier).fetchMe();
        if (mounted) {
          setState(() => _editing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF163A2C),
              content: Text('Profile updated successfully'),
            ),
          );
        }
      } else {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(msg ?? 'Update failed'),
          ),
        );
      }
    } on DioException catch (e) {
      if (mounted) {
        final m = e.response?.data is Map
            ? (e.response!.data as Map)['message']?.toString()
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(m ?? e.message ?? 'Network error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The camera button: with a photo, a choice of CHANGE PHOTO or REMOVE
  /// PHOTO (see profile_photo_actions.dart); without one, the gallery.
  Future<void> _onPhotoButton() async {
    final choice = await chooseProfilePhotoAction(
      context,
      hasPhoto: hasProfilePhoto(_avatarUrl),
    );
    if (!mounted || choice == null) return;
    if (choice == ProfilePhotoChoice.change) return _pickAndUploadAvatar();
    if (!await confirmRemoveProfilePhoto(context) || !mounted) return;
    setState(() => _uploadingAvatar = true);
    final error = await removeProfilePhoto(context);
    if (!mounted) return;
    setState(() {
      _uploadingAvatar = false;
      if (error == null) _avatarUrl = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: error == null
            ? const Color(0xFF163A2C)
            : const Color(0xFFC65B46),
        content: Text(error ?? kProfilePhotoRemoved),
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    final picker = ImagePicker();
    final x = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 88,
    );
    if (x == null || !mounted) return;
    final len = await File(x.path).length();
    if (len > 2 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFC65B46),
            content: Text('File too large (max 2MB)'),
          ),
        );
      }
      return;
    }
    setState(() => _uploadingAvatar = true);
    try {
      final res = await ref.read(apiClientProvider).uploadAvatar(x.path);
      final body = res.data;
      String? newUrl;
      if (body is Map && body['data'] is Map) {
        final d = body['data'] as Map;
        newUrl = d['fileUrl']?.toString() ?? d['url']?.toString();
      }
      if (newUrl == null || newUrl.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFFC65B46),
              content: Text('Upload failed'),
            ),
          );
        }
        return;
      }
      final patch = await ref.read(apiClientProvider).updateMe({
        'avatarUrl': newUrl,
      });
      final ok = patch.data is Map && (patch.data as Map)['status'] == true;
      if (ok) {
        setState(() => _avatarUrl = newUrl);
        await ref.read(authProvider.notifier).fetchMe();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF163A2C),
              content: Text('Profile photo updated'),
            ),
          );
        }
      } else {
        final msg = patch.data is Map
            ? (patch.data as Map)['message']?.toString()
            : null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFC65B46),
              content: Text(msg ?? 'Update failed'),
            ),
          );
        }
      }
    } on DioException catch (e) {
      if (mounted) {
        final m = e.response?.data is Map
            ? (e.response!.data as Map)['message']?.toString()
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(m ?? 'Upload failed'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.5,
    );
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    if (_loading) {
      return Scaffold(
        backgroundColor: bg,
        body: Center(
          child: CircularProgressIndicator.adaptive(
            valueColor: AlwaysStoppedAnimation<Color>(
              M4Theme.loaderGreen(context),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(textPrimary, muted, card, border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _avatarSection(),
                    const SizedBox(height: 28),
                    _field(
                      label: 'FULL NAME',
                      controller: _name,
                      icon: LucideIcons.user,
                      keyboardType: TextInputType.name,
                      inputFormatters: Validators.nameFormatters,
                      textPrimary: textPrimary,
                      muted: muted,
                      isDark: isDark,
                      border: border,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      label: 'EMAIL ADDRESS',
                      controller: _email,
                      icon: LucideIcons.mail,
                      keyboardType: TextInputType.emailAddress,
                      inputFormatters: Validators.emailFormatters,
                      textPrimary: textPrimary,
                      muted: muted,
                      isDark: isDark,
                      border: border,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      label: 'PHONE NUMBER',
                      controller: _phone,
                      icon: LucideIcons.phone,
                      keyboardType: TextInputType.phone,
                      inputFormatters: Validators.phoneFormatters,
                      textPrimary: textPrimary,
                      muted: muted,
                      isDark: isDark,
                      border: border,
                    ),
                    const SizedBox(height: 16),
                    _dobField(textPrimary, muted, isDark, border),
                    const SizedBox(height: 16),
                    _field(
                      label: 'MAILING ADDRESS',
                      controller: _address,
                      icon: LucideIcons.mapPin,
                      maxLines: 3,
                      textPrimary: textPrimary,
                      muted: muted,
                      isDark: isDark,
                      border: border,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      label: 'BIO',
                      controller: _bio,
                      icon: LucideIcons.fileText,
                      maxLines: 4,
                      textPrimary: textPrimary,
                      muted: muted,
                      isDark: isDark,
                      border: border,
                    ),
                    if (_editing) ...[
                      const SizedBox(height: 24),
                      _actionRow(textPrimary, border),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(Color textPrimary, Color muted, Color card, Color border) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Material(
            color: card,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: () => context.canPop()
                  ? context.pop()
                  : context.go('/investor/home'),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Icon(
                  LucideIcons.arrowLeft,
                  size: 18,
                  color: textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MY PROFILE',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.3,
                    color: textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (!_editing)
            Material(
              color: card,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: _enterEdit,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: border),
                  ),
                  child: Icon(LucideIcons.edit2, size: 16, color: muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _avatarSection() {
    return Center(
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      _ink.withValues(alpha: 0.2),
                      _ink.withValues(alpha: 0.1),
                    ],
                  ),
                  border: Border.all(color: _ink.withValues(alpha: 0.3)),
                  boxShadow: [
                    BoxShadow(
                      color: _ink.withValues(alpha: 0.1),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
                  child: _avatarUrl != null && _avatarUrl!.isNotEmpty
                      ? CachedNetworkImage(
                          // The avatar's small copy (image_variants.dart).
                          imageUrl: sizedImageUrl(
                            ref.read(apiClientProvider).resolveUrl(_avatarUrl!),
                            ImageSize.thumb,
                          ),
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          // Width only. Constraining BOTH resizes the source
                          // to an exact square and throws the aspect ratio
                          // away, which left every non-square photo squeezed.
                          memCacheWidth:
                              (96 * MediaQuery.of(context).devicePixelRatio)
                                  .round(),
                          fadeInDuration: Duration.zero,
                          errorWidget: (_, __, ___) => const Icon(
                            LucideIcons.user,
                            size: 40,
                            color: _ink,
                          ),
                        )
                      : const Center(
                          child: Icon(LucideIcons.user, size: 40, color: _ink),
                        ),
                ),
              ),
              if (_uploadingAvatar)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color: Colors.black54,
                    ),
                    child: const Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            const Color(0xFFF4EFE3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_editing)
                Positioned(
                  bottom: -8,
                  right: -8,
                  child: Material(
                    color: _ink,
                    shape: const CircleBorder(),
                    elevation: 4,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _uploadingAvatar ? null : _onPhotoButton,
                      child: const Padding(
                        padding: EdgeInsets.all(9),
                        child: Icon(
                          LucideIcons.camera,
                          size: 16,
                          // Flipped with the badge: dark-on-green would be an
                          // invisible icon.
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _ink.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _ink.withValues(alpha: 0.2)),
            ),
            child: Text(
              'PLATINUM MEMBER',
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: _ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    required Color textPrimary,
    required Color muted,
    required bool isDark,
    required Color border,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    int maxLines = 1,
  }) {
    final enabled = _editing;
    final fillColor = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.black.withValues(alpha: 0.02);
    final borderColor = enabled ? _ink.withValues(alpha: 0.5) : border;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: muted,
            ),
          ),
        ),
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          maxLines: maxLines,
          style: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: enabled ? textPrimary : textPrimary.withValues(alpha: 0.8),
          ),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: Padding(
              padding: EdgeInsets.only(
                left: 12,
                right: 8,
                bottom: maxLines > 1 ? (maxLines - 1) * 18.0 : 0,
              ),
              child: Icon(icon, size: 16, color: muted),
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 20,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 14,
            ),
            filled: true,
            fillColor: fillColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderColor),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: _ink),
            ),
          ),
        ),
      ],
    );
  }

  // Tappable Date of Birth field — opens the wheel picker (web parity).
  Widget _dobField(Color textPrimary, Color muted, bool isDark, Color border) {
    final enabled = _editing;
    final fillColor = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.black.withValues(alpha: 0.02);
    final borderColor = enabled ? _ink.withValues(alpha: 0.5) : border;
    String display = 'SELECT DATE';
    if (_dob.isNotEmpty) {
      try {
        display = DateFormat('d MMM y').format(DateTime.parse(_dob));
      } catch (_) {}
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'DATE OF BIRTH',
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: muted,
            ),
          ),
        ),
        GestureDetector(
          onTap: enabled ? _pickDob : null,
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.calendar, size: 16, color: muted),
                const SizedBox(width: 12),
                Text(
                  display,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _dob.isEmpty
                        ? muted
                        : (enabled
                              ? textPrimary
                              : textPrimary.withValues(alpha: 0.8)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickDob() async {
    DateTime initial;
    try {
      initial = _dob.isNotEmpty ? DateTime.parse(_dob) : DateTime(2000);
    } catch (_) {
      initial = DateTime(2000);
    }
    // The one M4 chooser, same as every booking sheet: starts on today and
    // runs forward.
    final now = DateTime.now();
    final picked = await showM4DateTimeSheet(
      context,
      initial: initial,
      minDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null) {
      setState(() => _dob = DateFormat('yyyy-MM-dd').format(picked));
    }
  }

  Widget _actionRow(Color textPrimary, Color border) {
    return Row(
      children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _saving ? null : _cancelEdit,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Text(
                  'CANCEL',
                  style: GoogleFonts.gelasio(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Material(
            color: _ink,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: _saving ? null : _save,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 52,
                alignment: Alignment.center,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Text(
                        'SAVE CHANGES',
                        style: GoogleFonts.gelasio(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          // Flipped with the button fill, same as CP.
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
