import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/utils/toast_timing.dart';

/// A toast that sits ABOVE an open bottom sheet or dialog.
///
/// [ScaffoldMessenger] hands its SnackBar to the nearest [Scaffold], which for
/// a sheet or dialog route is the page underneath — so a message raised from
/// inside a popup form was drawn behind it and the user saw nothing. The root
/// [Overlay] is above every route. (Same look as the About page's enquiry
/// popup toast.)
void showTopToast(
  BuildContext context,
  String message, {
  bool success = false,
}) {
  // On screen for kToastDuration (1.5 s), fading in and out.
  showOverlayToast(
    context,
    place: (ctx, child) => Positioned(
      top: MediaQuery.of(ctx).padding.top + 16,
      left: 20,
      right: 20,
      child: child,
    ),
    card: Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: success ? const Color(0xFF163A2C) : const Color(0xFFC65B46),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Text(
          message,
          style: GoogleFonts.inter(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
      ),
    ),
  );
}
