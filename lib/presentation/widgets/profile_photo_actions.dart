import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';

/// Removing the profile photo, the same way in every portal (customer
/// Profile Settings, partner Settings, investor My Profile).
///
/// The camera button on the photo:
/// * no photo yet → opens the gallery straight away, as before;
/// * a photo → a small panel: CHANGE PHOTO (the gallery, as before) or
///   REMOVE PHOTO, which asks once more and then clears it on the server
///   (PATCH /api/auth/me with an empty `avatarUrl`). The default picture
///   (the person icon / initials) then shows everywhere the photo did.
enum ProfilePhotoChoice { change, remove }

const kProfilePhotoRemoved = 'Profile photo removed';
const kProfilePhotoRemoveFailed =
    'Could not remove the photo. Please try again.';

/// True when [url] is a real photo (not missing, empty or blank).
bool hasProfilePhoto(Object? url) => (url?.toString().trim() ?? '').isNotEmpty;

/// What the camera button should do. Null = closed without a choice.
Future<ProfilePhotoChoice?> chooseProfilePhotoAction(
  BuildContext context, {
  required bool hasPhoto,
}) async {
  if (!hasPhoto) return ProfilePhotoChoice.change;
  return showM4Sheet<ProfilePhotoChoice>(
    context: context,
    builder: (ctx) => const _PhotoOptionsPanel(),
  );
}

/// "Remove profile photo?" — true only when the person confirms.
Future<bool> confirmRemoveProfilePhoto(BuildContext context) async {
  const title = 'Remove profile photo?';
  const message =
      'Your photo will be removed from your profile. You can add a new one '
      'at any time.';
  final yes = await showM4Dialog<bool>(
    context: context,
    iosAlert: (ctx) => M4IosAlert(
      title: title,
      message: message,
      actions: [
        M4IosAlertAction(
          'Cancel',
          isDefault: true,
          onPressed: () => Navigator.pop(ctx, false),
        ),
        M4IosAlertAction(
          'Remove',
          isDestructive: true,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
    builder: (ctx) => AlertDialog(
      title: Text(title, style: GoogleFonts.inter(fontWeight: FontWeight.w500)),
      content: const Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(
            'Remove',
            style: TextStyle(color: Theme.of(ctx).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Clears the signed-in account's photo: PATCH /api/auth/me
/// `{"avatarUrl": ""}`. Returns null when it is gone, otherwise the reason
/// to show (the server's own message when it gives one).
///
/// Only counts as removed when the server no longer has a photo — neither in
/// its reply nor in a fresh read of the account — so the app never says
/// "removed" while the server kept it.
Future<String?> removeProfilePhoto(BuildContext context) async {
  // Taken now: the page may close while the server answers, and a closed
  // page can no longer reach the app's state.
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final res = await container.read(apiClientProvider).updateMe({
      'avatarUrl': '',
    });
    final body = res.data;
    if (body is! Map || body['status'] != true) {
      final msg = body is Map ? body['message']?.toString().trim() : null;
      return (msg == null || msg.isEmpty) ? kProfilePhotoRemoveFailed : msg;
    }
    if (_carriesPhoto(body['data'])) return kProfilePhotoRemoveFailed;
  } catch (e) {
    return friendlyApiError(e, fallback: kProfilePhotoRemoveFailed);
  }
  // The session's copy first, so every screen shows the default picture now.
  final auth = container.read(authProvider.notifier);
  final current = container.read(authProvider).user;
  if (current != null) {
    auth.setUser({...current, 'avatarUrl': '', 'avatar': ''});
  }
  // Then a fresh read of the account (GET /api/auth/me): it confirms the
  // photo is gone, as the reply need not list it, and saves the phone's copy
  // for the next start. Offline, the session simply stays as set above.
  await auth.fetchMe();
  if (_carriesPhoto(container.read(authProvider).user)) {
    return kProfilePhotoRemoveFailed;
  }
  return null;
}

/// An account map that still has a photo (`avatar` is the older name the
/// Profile tabs also read).
bool _carriesPhoto(Object? user) =>
    user is Map &&
    (hasProfilePhoto(user['avatarUrl']) || hasProfilePhoto(user['avatar']));

class _PhotoOptionsPanel extends StatelessWidget {
  const _PhotoOptionsPanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final danger = scheme.error;
    TextStyle label(Color color) => GoogleFonts.inter(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.4,
      color: color,
    );
    return Padding(
      // Above the phone's 3-button bar.
      padding: EdgeInsets.only(
        top: 8,
        bottom: 12 + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
            child: Text(
              'PROFILE PHOTO',
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: scheme.onSurface,
              ),
            ),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: Icon(LucideIcons.image, color: scheme.onSurface),
            title: Text('Change photo', style: label(scheme.onSurface)),
            onTap: () => Navigator.pop(context, ProfilePhotoChoice.change),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: Icon(LucideIcons.trash2, color: danger),
            title: Text('Remove photo', style: label(danger)),
            onTap: () => Navigator.pop(context, ProfilePhotoChoice.remove),
          ),
        ],
      ),
    );
  }
}
