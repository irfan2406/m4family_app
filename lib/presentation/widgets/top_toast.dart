import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      top: MediaQuery.of(ctx).padding.top + 16,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: success
                  ? const Color(0xFF163A2C)
                  : const Color(0xFFC65B46),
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
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 3), () {
    if (entry.mounted) entry.remove();
  });
}
