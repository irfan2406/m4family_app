import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';
import 'package:m4_mobile/presentation/widgets/profile_photo_actions.dart';

/// CP Configuration — parity with web `app/(cp)/cp/settings/page.tsx`.
class CpProfileSettingsScreen extends ConsumerStatefulWidget {
  const CpProfileSettingsScreen({super.key});

  @override
  ConsumerState<CpProfileSettingsScreen> createState() =>
      _CpProfileSettingsScreenState();
}

class _CpProfileSettingsScreenState
    extends ConsumerState<CpProfileSettingsScreen> {
  // Accent for this screen: M4 deep green (was gold, which read as yellow).
  static const _purple = Color(0xFF0C312B);
  // Gradient partner for the accent: mid green, not navy.
  static const _indigo = Color(0xFF1C4535);

  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _company = TextEditingController();
  final _rera = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _uploadingAvatar = false;
  String? _dobIso;
  String? _avatarUrl;

  bool _sessionsBusy = false;
  bool _deleteBusy = false;

  final _curPass = TextEditingController();
  final _newPass = TextEditingController();
  final _confPass = TextEditingController();

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _email.dispose();
    _phone.dispose();
    _company.dispose();
    _rera.dispose();
    _curPass.dispose();
    _newPass.dispose();
    _confPass.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).getCurrentUser();
      final body = res.data;
      Map<String, dynamic>? u;
      if (body is Map && body['data'] is Map) {
        u = Map<String, dynamic>.from(body['data'] as Map);
      } else if (body is Map && body['status'] == true && body['data'] is Map) {
        u = Map<String, dynamic>.from(body['data'] as Map);
      }
      u ??= ref.read(authProvider).user;
      if (u != null) {
        // Show the name exactly as stored (was force-uppercased on load, so a
        // saved "Abuzar" came back as "ABUZAR").
        _first.text = u['firstName']?.toString() ?? '';
        _last.text = u['lastName']?.toString() ?? '';
        _email.text = u['email']?.toString() ?? '';
        _phone.text = u['phone']?.toString() ?? '';
        _company.text = u['companyName']?.toString() ?? '';
        _rera.text = u['reraNumber']?.toString() ?? '';
        final av = u['avatarUrl'] ?? u['avatar'];
        _avatarUrl = av?.toString();
        final raw = u['dob'];
        if (raw != null && raw.toString().isNotEmpty) {
          try {
            final d = DateTime.parse(raw.toString());
            _dobIso = DateFormat('yyyy-MM-dd').format(d);
          } catch (_) {
            _dobIso = null;
          }
        }
      }
    } catch (e) {
      debugPrint('CP settings load: $e');
      final u = ref.read(authProvider).user;
      if (u != null) {
        // Show the name exactly as stored (was force-uppercased on load, so a
        // saved "Abuzar" came back as "ABUZAR").
        _first.text = u['firstName']?.toString() ?? '';
        _last.text = u['lastName']?.toString() ?? '';
        _email.text = u['email']?.toString() ?? '';
        _phone.text = u['phone']?.toString() ?? '';
        _company.text = u['companyName']?.toString() ?? '';
        _rera.text = u['reraNumber']?.toString() ?? '';
        final av = u['avatarUrl'] ?? u['avatar'];
        _avatarUrl = av?.toString();
        final raw = u['dob'];
        if (raw != null && raw.toString().isNotEmpty) {
          try {
            final d = DateTime.parse(raw.toString());
            _dobIso = DateFormat('yyyy-MM-dd').format(d);
          } catch (_) {}
        }
      }
    }
    if (mounted) setState(() => _loading = false);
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
        // Apply the new photo to the session directly. Re-fetching /me here
        // used to be the only update path, so if that call returned a cached
        // or stale record the avatar appeared unchanged despite the success
        // toast.
        final current = ref.read(authProvider).user;
        if (current != null) {
          final merged = Map<String, dynamic>.from(current);
          merged['avatarUrl'] = newUrl;
          merged['avatar'] = newUrl;
          ref.read(authProvider.notifier).setUser(merged);
        }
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
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _save() async {
    final vErr =
        Validators.nameError(_first.text, field: 'first name') ??
        Validators.nameError(_last.text, field: 'last name') ??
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
      final res = await ref.read(apiClientProvider).updateMe({
        'firstName': _first.text.trim(),
        'lastName': _last.text.trim(),
        'phone': _phone.text.trim(),
        'companyName': _company.text.trim(),
        'reraNumber': _rera.text.trim(),
        if (_dobIso != null && _dobIso!.isNotEmpty) 'dob': _dobIso,
      });
      if (!mounted) return;
      final ok = res.data is Map && (res.data as Map)['status'] == true;
      if (ok) {
        // The PATCH already returns the saved user — apply it locally so the
        // change shows instantly. Previously this awaited a SECOND round-trip
        // (fetchMe) before doing anything, which is why saving felt slow; that
        // refresh now runs in the background just to reconcile.
        final updated = (res.data as Map)['data'];
        if (updated is Map) {
          final merged = Map<String, dynamic>.from(updated);
          // The profile header prefers `fullName`. The backend does not always
          // recompute it from firstName/lastName, so a rename appeared to save
          // (success toast, PATCH 200) while the header kept the old name.
          // Rebuild it from what was just submitted.
          final first = _first.text.trim();
          final last = _last.text.trim();
          final rebuilt = [first, last].where((p) => p.isNotEmpty).join(' ');
          if (rebuilt.isNotEmpty) {
            merged['fullName'] = rebuilt;
            merged['firstName'] = first;
            merged['lastName'] = last;
          }
          ref.read(authProvider.notifier).setUser(merged);
        }
        _toast('Profile updated successfully', success: true);
        // No background fetchMe here: /me can return a stale `fullName`, which
        // would immediately overwrite the rename we just applied and make the
        // save look like it did nothing.
      } else {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        _toast(msg ?? 'Update failed');
      }
    } on DioException catch (e) {
      if (mounted) {
        final m = e.response?.data is Map
            ? (e.response!.data as Map)['message']?.toString()
            : null;
        _toast(m ?? 'Network error. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Red on failure, green on success.
  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: success
              ? const Color(0xFF163A2C)
              : const Color(0xFFC65B46),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  // Web parity: `IOSDateTimePicker` with mode="date" — absolute Day/Month/Year
  // wheels (no relative "Today" labels), "Select Date" title, CANCEL/CONFIRM
  // (not a live-commits-on-scroll "Done" button), and no minDate restriction
  // for a birthdate (web only applies minDate to future-scheduling pickers).
  Future<void> _pickDob() async {
    final now = DateTime.now();
    final initial = _dobIso != null
        ? DateTime.tryParse(_dobIso!) ?? DateTime(now.year - 30, 1, 1)
        : DateTime(now.year - 30, 1, 1);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    DateTime temp = initial;

    final result = await showM4Sheet<DateTime>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: dateSheetPadding(sheetCtx),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'SELECT DATE & TIME',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                  color: isDark ? Colors.white : const Color(0xFF155A4F),
                ),
              ),
            ),
            const SizedBox(height: 8),
            WheelDateTimePicker(
              initial: temp,
              // Starts on today and runs forward, matching the booking
              // pickers. Midnight rather than `now` so selecting today itself
              // isn't pushed to the current time by the floor.
              minDate: DateTime(now.year, now.month, now.day),
              isDark: isDark,
              onChanged: (dt) => temp = dt,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      side: BorderSide(
                        color: (isDark ? Colors.white : const Color(0xFF0C312B))
                            .withValues(alpha: 0.2),
                      ),
                      foregroundColor: isDark
                          ? Colors.white
                          : const Color(0xFF0C312B),
                    ),
                    child: Text(
                      'CANCEL',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheetCtx, temp),
                    style: FilledButton.styleFrom(
                      backgroundColor: isDark
                          ? Colors.white
                          : const Color(0xFF0C312B),
                      foregroundColor: isDark
                          ? Colors.black
                          : const Color(0xFFF4EFE3),
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      'CONFIRM',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _dobIso = DateFormat('yyyy-MM-dd').format(result));
    }
  }

  Future<void> _deactivateSessions() async {
    final go = await showM4Dialog<bool>(
      context: context,
      iosAlert: (ctx) => M4IosAlert(
        title: 'Deactivate sessions?',
        message: 'You will be logged out everywhere, including this device.',
        actions: [
          M4IosAlertAction(
            'Cancel',
            isDefault: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          M4IosAlertAction(
            'Continue',
            isDestructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
      builder: (ctx) => AlertDialog(
        title: Text(
          'Deactivate sessions?',
          style: GoogleFonts.inter(fontWeight: FontWeight.w500),
        ),
        content: const Text(
          'You will be logged out everywhere, including this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Continue',
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _sessionsBusy = true);
    try {
      final res = await ref.read(apiClientProvider).logoutAllSessions();
      if (!mounted) return;
      final ok = res.data is Map && (res.data as Map)['status'] == true;
      if (ok) {
        await ref.read(authProvider.notifier).logout();
        if (!mounted) return;
        // After logout, go to guest mode, not the login page.
        context.go('/home');
      } else {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(msg ?? 'Failed'),
          ),
        );
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(e.message ?? 'Error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sessionsBusy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final go = await showM4Dialog<bool>(
      context: context,
      iosAlert: (ctx) => M4IosAlert(
        title: 'Permanent deactivation',
        message:
            'CRITICAL: This will remove your data from M4 Family. Continue?',
        actions: [
          M4IosAlertAction(
            'Cancel',
            isDefault: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          M4IosAlertAction(
            'Deactivate',
            isDestructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
      builder: (ctx) => AlertDialog(
        title: Text(
          'Permanent deactivation',
          style: GoogleFonts.inter(fontWeight: FontWeight.w500),
        ),
        content: const Text(
          'CRITICAL: This will remove your data from M4 Family. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Deactivate',
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _deleteBusy = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await PushNotifications.deleteAccount(api, api.deleteMe);
      if (!mounted) return;
      final ok = res.data is Map && (res.data as Map)['status'] == true;
      if (ok) {
        await ref.read(authProvider.notifier).logout();
        if (!mounted) return;
        // After logout, go to guest mode, not the login page.
        context.go('/home');
      } else {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(msg ?? 'Failed'),
          ),
        );
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(e.message ?? 'Error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deleteBusy = false);
    }
  }

  void _openPasscodeDialog() {
    _curPass.clear();
    _newPass.clear();
    _confPass.clear();
    showM4Dialog<void>(
      context: context,
      builder: (ctx) {
        var submitting = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> submit() async {
              // PATCH /api/auth/change-password needs at least 6 (a shorter
              // one was sent and then refused by the server).
              if (_newPass.text.length < 6) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Color(0xFFC65B46),
                    content: Text('Passcode must be at least 6 digits'),
                  ),
                );
                return;
              }
              if (_newPass.text != _confPass.text) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Color(0xFFC65B46),
                    content: Text('New passcodes do not match'),
                  ),
                );
                return;
              }
              setDialogState(() => submitting = true);
              try {
                final res = await ref
                    .read(apiClientProvider)
                    .changePassword(
                      currentPassword: _curPass.text,
                      newPassword: _newPass.text,
                    );
                if (!context.mounted) return;
                final ok =
                    res.data is Map && (res.data as Map)['status'] == true;
                if (ok) {
                  Navigator.of(ctx).pop();
                  _curPass.clear();
                  _newPass.clear();
                  _confPass.clear();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        backgroundColor: Color(0xFF163A2C),
                        content: Text('Passcode updated successfully'),
                      ),
                    );
                  }
                } else {
                  final msg = res.data is Map
                      ? (res.data as Map)['message']?.toString()
                      : null;
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: const Color(0xFFC65B46),
                        content: Text(msg ?? 'Failed to update passcode'),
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
                      content: Text(m ?? 'Error updating passcode'),
                    ),
                  );
                }
              } finally {
                if (ctx.mounted) setDialogState(() => submitting = false);
              }
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              title: Text(
                'UPDATE SECURITY PASSCODE',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'SET A NEW 4–6 DIGIT SECURE ACCESS CODE',
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _passField(ctx, 'Current', _curPass),
                    const SizedBox(height: 12),
                    _passField(ctx, 'New', _newPass),
                    const SizedBox(height: 12),
                    _passField(ctx, 'Confirm', _confPass),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting ? null : () => Navigator.pop(ctx),
                  child: Text(
                    'CANCEL',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: submitting ? null : submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: _purple,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          'CONFIRM',
                          style: GoogleFonts.inter(
                            fontSize: 9,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _passField(BuildContext ctx, String label, TextEditingController c) {
    return _PasscodeField(label: label, controller: c);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_loading) {
      return Scaffold(
        backgroundColor: scheme.surface,
        body: Stack(
          children: [
            _ambient(),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'ESTABLISHING SECURE CONNECTION...',
                    style: GoogleFonts.gelasio(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                      color: scheme.onSurface.withValues(alpha: 0.68),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          _ambient(),
          SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, scheme),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 20, 28, 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionBar('ACCOUNT IDENTITY', scheme),
                        const SizedBox(height: 16),
                        _accountCard(scheme),
                        const SizedBox(height: 32),
                        _changePasscodeButton(scheme),
                        const SizedBox(height: 16),
                        _sessionsButton(scheme),
                        const SizedBox(height: 16),
                        _deleteAccountTextButton(scheme),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ambient() => const SizedBox.shrink();

  Widget _header(BuildContext context, ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.4),
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          Material(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: () => context.pop(),
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 32,
                height: 32,
                child: Icon(
                  LucideIcons.arrowLeft,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: _purple,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'CONFIGURATION',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                      color: scheme.onSurface.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_purple, _indigo]),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: _purple.withValues(alpha: 0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _saving ? null : _save,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Text(
                          'SAVE CHANGES',
                          style: GoogleFonts.inter(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionBar(String title, ColorScheme scheme) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 12,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(2),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.35),
                blurRadius: 8,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: GoogleFonts.gelasio(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.5,
            color: scheme.onSurface.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }

  Widget _accountCard(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
        // M4 card surface, not pure white (the palette defines lightCard as
        // "warm cream card (never white)"); solid neutral near-black in dark.
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF141B3A)
            : const Color(0xFFF4EFE3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark
                  ? 0.35
                  : 0.07,
            ),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.22),
                          width: 2,
                        ),
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.25,
                        ),
                      ),
                      child: ClipOval(
                        child: _avatarUrl != null && _avatarUrl!.isNotEmpty
                            ? CachedNetworkImage(
                                // The avatar's small copy (image_variants.dart).
                                imageUrl: sizedImageUrl(
                                  ref
                                      .read(apiClientProvider)
                                      .resolveUrl(_avatarUrl!),
                                  ImageSize.thumb,
                                ),
                                fit: BoxFit.cover,
                                alignment: Alignment.center,
                                // Decode by WIDTH only. A width AND a height
                                // resizes the source to exactly that square and
                                // ignores its aspect ratio, so the photo arrived
                                // already squashed and BoxFit.cover had nothing
                                // left to crop — that is the stretch.
                                memCacheWidth:
                                    (92 *
                                            MediaQuery.of(
                                              context,
                                            ).devicePixelRatio)
                                        .round(),
                                fadeInDuration: Duration.zero,
                                errorWidget: (_, __, ___) => Icon(
                                  LucideIcons.user,
                                  size: 40,
                                  color: scheme.outline,
                                ),
                              )
                            : Icon(
                                LucideIcons.user,
                                size: 40,
                                color: scheme.outline.withValues(alpha: 0.35),
                              ),
                      ),
                    ),
                    if (_uploadingAvatar)
                      Positioned.fill(
                        child: Container(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black54,
                          ),
                          child: const Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: -2,
                      right: -2,
                      child: Material(
                        color: scheme.primary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _uploadingAvatar ? null : _onPhotoButton,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(
                              LucideIcons.camera,
                              size: 16,
                              color: scheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'ACCOUNT AVATAR',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Recommended: square PNG/JPG · max 2MB',
                  style: GoogleFonts.inter(
                    fontSize: 8,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withValues(alpha: 0.68),
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _labeledField(
                  scheme,
                  'FIRST NAME',
                  TextField(
                    controller: _first,
                    // Type the name exactly as the user enters it — the field
                    // used to force ALL CAPS (keyboard caps-lock + an
                    // uppercase input formatter), so "Abuzar" became "ABUZAR".
                    textCapitalization: TextCapitalization.words,
                    keyboardType: TextInputType.name,
                    inputFormatters: Validators.nameFormatters,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w500,
                      fontSize: 16,
                      color: scheme.onSurface,
                    ),
                    decoration: _inputDec(
                      scheme,
                      prefix: Icon(
                        LucideIcons.user,
                        size: 16,
                        color: scheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeledField(
                  scheme,
                  'LAST NAME',
                  TextField(
                    controller: _last,
                    textCapitalization: TextCapitalization.words,
                    keyboardType: TextInputType.name,
                    inputFormatters: Validators.nameFormatters,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w500,
                      fontSize: 16,
                      color: scheme.onSurface,
                    ),
                    decoration: _inputDec(scheme),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _labeledField(
            scheme,
            'EMAIL (READ ONLY)',
            Stack(
              alignment: Alignment.centerRight,
              children: [
                TextField(
                  controller: _email,
                  readOnly: true,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: scheme.onSurface.withValues(alpha: 0.92),
                  ),
                  decoration:
                      _inputDec(
                        scheme,
                        prefix: Icon(
                          LucideIcons.mail,
                          size: 16,
                          color: scheme.onSurface.withValues(alpha: 0.5),
                        ),
                      ).copyWith(
                        filled: true,
                        fillColor: scheme.surface.withValues(alpha: 0.85),
                        contentPadding: const EdgeInsets.fromLTRB(
                          12,
                          14,
                          96,
                          14,
                        ),
                      ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF163A2C).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF163A2C).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.check,
                          size: 12,
                          color: Color(0xFF163A2C),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'VERIFIED',
                          style: GoogleFonts.inter(
                            fontSize: 8,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF155A4F),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _labeledField(
            scheme,
            'SECURE CONTACT',
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: Validators.phoneFormatters,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: scheme.onSurface.withValues(alpha: 0.92),
              ),
              decoration: _inputDec(
                scheme,
                prefix: Icon(
                  LucideIcons.phone,
                  size: 16,
                  color: scheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _labeledField(
                  scheme,
                  'FIRM NAME',
                  TextField(
                    controller: _company,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: scheme.onSurface.withValues(alpha: 0.92),
                    ),
                    decoration: _inputDec(scheme),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeledField(
                  scheme,
                  'RERA NUMBER',
                  TextField(
                    controller: _rera,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: scheme.onSurface.withValues(alpha: 0.92),
                    ),
                    decoration: _inputDec(scheme),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _labeledField(
            scheme,
            'DATE OF BIRTH',
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _pickDob,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.calendar,
                        size: 16,
                        color: scheme.onSurface.withValues(alpha: 0.5),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _dobIso == null || _dobIso!.isEmpty
                              ? 'dd-mm-yyyy'
                              : DateFormat(
                                  'dd-MM-yyyy',
                                ).format(DateTime.parse(_dobIso!)),
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: scheme.onSurface.withValues(
                              alpha: _dobIso == null || _dobIso!.isEmpty
                                  ? 0.68
                                  : 0.92,
                            ),
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronDown,
                        size: 16,
                        color: scheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDec(ColorScheme scheme, {Widget? prefix}) {
    return InputDecoration(
      isDense: true,
      prefixIcon: prefix != null
          ? Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: prefix,
            )
          : null,
      prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 48),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      filled: true,
      fillColor: scheme.surface.withValues(alpha: 0.72),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.55)),
      ),
    );
  }

  Widget _labeledField(ColorScheme scheme, String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.gelasio(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: scheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
        ),
        field,
      ],
    );
  }

  Widget _changePasscodeButton(ColorScheme scheme) {
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: _openPasscodeDialog,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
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
                    'CHANGE ACCESS PASSCODE',
                    style: GoogleFonts.gelasio(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: scheme.onSurface.withValues(alpha: 0.82),
                    ),
                  ),
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: scheme.onSurface.withValues(alpha: 0.45),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sessionsButton(ColorScheme scheme) {
    return Material(
      color: scheme.error.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: _sessionsBusy ? null : _deactivateSessions,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.error.withValues(alpha: 0.22)),
          ),
          alignment: Alignment.center,
          child: _sessionsBusy
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(scheme.error),
                  ),
                )
              : Text(
                  'SECURITY LOGOUT (ALL DEVICES)',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: scheme.error,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _deleteAccountTextButton(ColorScheme scheme) {
    return TextButton(
      onPressed: _deleteBusy ? null : _deleteAccount,
      child: _deleteBusy
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator.adaptive(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(
                  scheme.onSurface.withValues(alpha: 0.3),
                ),
              ),
            )
          : Text(
              'DELETE ACCOUNT PERMANENTLY',
              style: GoogleFonts.gelasio(
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: 2.5,
                color: scheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
    );
  }
}

/// One field of UPDATE SECURITY PASSCODE (CURRENT, NEW or CONFIRM), with an
/// eye button to show or hide what was typed — the same eye / eye-off icons
/// as the partner login and Change Password pages. Hidden to start with. Each
/// field keeps its own setting (also while the keyboard opens and closes).
class _PasscodeField extends StatefulWidget {
  const _PasscodeField({required this.label, required this.controller});

  final String label;
  final TextEditingController controller;

  @override
  State<_PasscodeField> createState() => _PasscodeFieldState();
}

class _PasscodeFieldState extends State<_PasscodeField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label.toUpperCase(),
          style: GoogleFonts.gelasio(
            fontSize: 8,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: widget.controller,
          obscureText: _hidden,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontWeight: FontWeight.w700,
            letterSpacing: 6,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            // As wide as the eye button, so the code stays in the middle.
            prefixIcon: const SizedBox(width: 48),
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Show passcode' : 'Hide passcode',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
