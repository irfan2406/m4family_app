import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/widgets/side_menu_button.dart';
import 'package:m4_mobile/presentation/providers/support_provider.dart';
import 'package:m4_mobile/data/models/ticket_model.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/screens/support/schedule_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/support/help_center_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_logs_screen.dart';
import 'package:m4_mobile/presentation/screens/support/create_ticket_screen.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:m4_mobile/core/utils/schedule_visit_route.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'dart:ui';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key, this.showBack = false});

  /// Off for the Support tab, which the bottom bar leads out of. On only for
  /// the bare /support page, which has no bar and would otherwise be a dead end.
  final bool showBack;

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(supportProvider.notifier).fetchTickets();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(supportProvider);
    // Web parity: only the User and Investor Support Hub pages have an
    // "Operational Logs" section — the CP page (`(cp)/cp/support/page.tsx`)
    // has none at all.
    final authState = ref.watch(authProvider);
    final role = (authState.user?['role'] ?? authState.role ?? '')
        .toString()
        .toLowerCase();
    final showOperationalLogs = role != 'cp';

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
        ),
        child: SafeArea(
          // Edge-to-edge: content runs under the gesture bar so scrolling fills
          // the screen. Trailing padding keeps the last item reachable.
          bottom: false,
          child: Column(
            children: [
              // Header
              _buildHeader(context),

              Expanded(
                child: RefreshIndicator.adaptive(
                  onRefresh: () =>
                      ref.read(supportProvider.notifier).fetchTickets(),
                  color: Theme.of(context).colorScheme.onSurface,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 96),
                    children: [
                      const SizedBox(height: 20),
                      _buildSupportMatrix(),
                      if (showOperationalLogs) ...[
                        // 10 + the taller VIEW ALL LOGS tap area = the old 40.
                        const SizedBox(height: 10),
                        _buildOperationalLogsHeader(),
                        const SizedBox(height: 20),
                        if (state.isLoading && state.tickets.isEmpty)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(40.0),
                              child: CircularProgressIndicator.adaptive(
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white24,
                                ),
                              ),
                            ),
                          )
                        else if (state.tickets.isEmpty)
                          _buildEmptyState()
                        else
                          ...state.tickets
                              .take(3)
                              .map(
                                (t) => _TicketPreviewItem(
                                  ticket: t,
                                  // The card was display-only, so tapping a log
                                  // did nothing. It opens its ticket now, on
                                  // the route belonging to the portal the user
                                  // is in.
                                  onTap: () {
                                    final id = (t.id).toString();
                                    if (id.isEmpty) return;
                                    final prefix = role == 'investor'
                                        ? '/investor/support/tickets'
                                        : role == 'cp'
                                        ? '/cp/support/tickets'
                                        : '/support/tickets';
                                    context.push('$prefix/$id');
                                  },
                                ),
                              ),
                      ],
                      const SizedBox(height: 120), // Bottom padding
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _goBack() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else if (!ShellBackScope.goBack(context)) {
      // A tab: back to the page it was opened from (ShellBackScope).
      context.go('/home');
    }
  }

  Widget _buildHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Flexed: back button + title had no flex, so on a narrow screen the
          // title ran past the menu button off the right edge.
          Expanded(
            child: Row(
              children: [
                if (widget.showBack) ...[
                  GestureDetector(
                    onTap: _goBack,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: isLight ? 0.65 : 0.25,
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Icon(
                        LucideIcons.arrowLeft,
                        color: scheme.onSurface,
                        size: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
                // Web parity: no "M4 FAMILY" kicker on any portal's Support Hub
                // header — just the title.
                Flexible(
                  child: Text(
                    'SUPPORT HUB',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.gelasio(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SideMenuButton(),
        ],
      ),
    ).animate().fadeIn().slideY(begin: -0.1);
  }

  Widget _buildSupportMatrix() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SUPPORT MATRIX',
          style: GoogleFonts.gelasio(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 12.0;
            // One column per ~170dp of width: a phone in portrait keeps its
            // two, a landscape phone or tablet fits all four in one row
            // instead of stretching two across the screen.
            final columns = (constraints.maxWidth / 170).floor().clamp(2, 4);
            final cellWidth =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            // The design shape, but never taller than a card needs to be —
            // that cap is what stops a wide cell becoming a full-height panel.
            // Larger phone text needs a taller card for the same two lines.
            final textGrowth = MediaQuery.textScalerOf(context).scale(10) / 10;
            final cellHeight =
                (cellWidth / 1.05).clamp(140.0, 200.0) +
                (textGrowth - 1).clamp(0.0, 1.0) * 48;

            return GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              childAspectRatio: cellWidth / cellHeight,
              children: [
                // Raise a support ticket (the create-ticket screen had no
                // customer-facing entry before this).
                _MatrixItem(
                  icon: LucideIcons.ticket,
                  title: 'Raise a Ticket',
                  subtitle: 'Report an issue or query',
                  color: scheme.onSurface,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const CreateTicketScreen(),
                      ),
                    );
                  },
                ),
                _MatrixItem(
                  icon: LucideIcons.messageCircle,
                  title: 'WhatsApp Support',
                  subtitle: 'Instant help via WhatsApp',
                  color: scheme.onSurface,
                  onTap: SupportHandlers.launchWhatsApp,
                ),
                _MatrixItem(
                  icon: LucideIcons.calendar,
                  title: 'Schedule Visit',
                  subtitle: 'Book a site tour',
                  color: scheme.onSurface,
                  onTap: () {
                    // Partner: the Book Visit form (POST /api/cp/visits), as
                    // on the website, so the visit is saved under them.
                    if (isPartnerAccount(ref.read(authProvider))) {
                      context.push(cpScheduleVisitPath);
                      return;
                    }
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const ScheduleVisitScreen(),
                      ),
                    );
                  },
                ),
                _MatrixItem(
                  icon: LucideIcons.phone,
                  title: 'Call Us',
                  subtitle: 'Speak with our support team',
                  color: scheme.onSurface,
                  onTap: () => context.push('/support/contact'),
                ),
                _MatrixItem(
                  icon: LucideIcons.helpCircle,
                  title: 'Help Center',
                  subtitle: 'Read our FAQs & Guides',
                  color: scheme.onSurface,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const HelpCenterScreen(),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ],
    ).animate().fadeIn(delay: 200.ms).scale(begin: const Offset(0.98, 0.98));
  }

  Widget _buildOperationalLogsHeader() {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Neither side had a flex, so the two labels together were wider than
        // the row on a narrow screen (or at a larger system font) and ran off
        // the right edge. The heading takes what it needs, the action shrinks.
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'OPERATIONAL LOGS',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.gelasio(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 4),
              Container(width: 32, height: 2, color: scheme.onSurface),
            ],
          ),
        ),
        const SizedBox(width: 12),
        // The tap area reaches 34 above the label (48 tall in all) and a
        // little to its left; the label stays on the heading's baseline.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                // The user's own tickets (GET /api/tickets). /api/logs is
                // admin-only, so the old Operational Logs page only ever
                // showed made-up entries.
                builder: (context) => const SupportLogsScreen(),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.only(left: 12, top: 34),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'VIEW ALL LOGS',
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Center(
        child: Text(
          'No active tickets.',
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface.withValues(alpha: 0.68),
            letterSpacing: 0,
          ),
        ),
      ),
    ).animate().fadeIn();
  }
}

class _MatrixItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _MatrixItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A narrow card (a 320dp phone) gets less padding, so its text keeps
    // the room it needs.
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.all(box.maxWidth < 150 ? 14 : 20),
          decoration: BoxDecoration(
            // Web parity: white card with a soft shadow.
            color: scheme.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
            boxShadow: Theme.of(context).brightness == Brightness.dark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          // Web parity: left-aligned — icon top-left, title-case title below.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  color: scheme.surface,
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const Spacer(),
              // The grid gives every card the same fixed height, so the text
              // has to stay within it: at a larger system font 'WhatsApp
              // Support' wrapped onto a second line and ran past the bottom.
              // Both lines fit as they are at the design size.
              // Shrinks a little rather than cutting the name ('Raise a Tic…'
              // on a 320dp phone); full size wherever it fits.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle.toUpperCase(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  color: scheme.onSurface.withValues(alpha: 0.68),
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TicketPreviewItem extends StatelessWidget {
  final dynamic ticket;
  final VoidCallback onTap;

  const _TicketPreviewItem({required this.ticket, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The same number as Ticket Logs and the chat: the server's ticketId,
    // else the id's last 8 characters (this row showed the FIRST 8, so one
    // ticket had two numbers).
    final id = ticket is TicketModel
        ? (ticket as TicketModel).displayId
        : (ticket.id ?? '').toString();
    final title = (ticket.subject ?? 'Support Query').toString();
    final status = (ticket.status ?? 'Open').toString();
    final isOpen =
        status.toLowerCase() == 'open' || status.toLowerCase() == 'in progress';
    // The status badge follows the app green. It was a one-off gold that
    // belonged to no other surface on this screen.
    final badgeBg = isOpen
        ? M4Theme.forestGreen.withOpacity(0.1)
        : Colors.greenAccent.withOpacity(0.12);
    final badgeFg = isOpen ? M4Theme.forestGreen : Colors.greenAccent;
    return GestureDetector(
      onTap: onTap,
      // Opaque so the whole card answers a tap, not only the painted pixels.
      behavior: HitTestBehavior.opaque,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF141B3A).withOpacity(0.8)
                  : Colors.white.withOpacity(0.6),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isDark
                    ? Colors.white.withOpacity(0.05)
                    : Colors.white.withOpacity(0.6),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              // Ticket id chip: app green, not the one-off gold.
                              color: M4Theme.forestGreen.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              id.isEmpty ? '—' : id,
                              style: GoogleFonts.inter(
                                color: M4Theme.forestGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              title.toUpperCase(),
                              style: GoogleFonts.inter(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            LucideIcons.clock,
                            size: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.2),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            DateFormat(
                              'MMM d',
                            ).format(ticket.createdAt).toUpperCase(),
                            style: GoogleFonts.inter(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurface.withOpacity(0.62),
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: GoogleFonts.inter(
                      color: badgeFg,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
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
}
