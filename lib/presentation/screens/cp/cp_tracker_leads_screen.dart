import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// The four Success Pipeline tiles. Each one opens its own page.
enum CpLeadCategory {
  visits('VISITS', null, Color(0xFF0C312B), 'No visits yet.'),
  interested(
    'INTERESTED',
    'INTERESTED',
    Color(0xFF2E7D32),
    'No interested leads yet.',
  ),
  notInterested(
    'NOT INTERESTED',
    'NOT_INTERESTED',
    Color(0xFFC65B46),
    'No leads marked as not interested yet.',
  ),
  closed('CLOSED', 'CLOSED', Color(0xFF163A2C), 'No closed deals yet.');

  const CpLeadCategory(this.title, this.status, this.accent, this.emptyText);

  final String title;

  /// Lead status to filter by, or null for "every booked visit".
  final String? status;
  final Color accent;
  final String emptyText;
}

/// The same record read from either endpoint: a visit (`GET /api/cp/visits`)
/// or a lead (`GET /api/leads`) name their fields differently.
class CpLeadInfo {
  CpLeadInfo(dynamic raw) : _m = raw is Map ? raw : const {};

  final Map _m;

  static final _objectId = RegExp(r'^[0-9a-fA-F]{24}$');

  /// First non-blank text among [values]; a bare database id is not text.
  static String _first(Iterable<dynamic> values) {
    for (final v in values) {
      if (v == null || v is Map) continue;
      final s = (v is List ? v.join(', ') : v.toString()).trim();
      if (s.isNotEmpty && !_objectId.hasMatch(s)) return s;
    }
    return '';
  }

  dynamic _in(String key, String field) {
    final v = _m[key];
    return v is Map ? v[field] : null;
  }

  static String _date(dynamic raw) {
    final dt = raw == null ? null : DateTime.tryParse(raw.toString());
    return dt == null ? '' : DateFormat('MMM d, y').format(dt.toLocal());
  }

  String get name {
    final n = _first([
      _m['referralName'],
      _m['clientName'],
      _m['name'],
      _m['customerName'],
    ]);
    return n.isEmpty ? 'Lead' : n;
  }

  String get phone =>
      _first([_m['referralPhone'], _m['clientPhone'], _m['phone']]);

  String get email =>
      _first([_m['referralEmail'], _m['clientEmail'], _m['email']]);

  String get property {
    final p = _first([
      _m['projectName'],
      _in('project', 'title'),
      _m['project'],
      _in('projectId', 'title'),
      _in('projectId', 'name'),
    ]);
    return p.isEmpty ? 'General' : p;
  }

  bool get isClosed =>
      _m['closed'] == true ||
      _m['leadStatus']?.toString().trim().toUpperCase() == 'CLOSED';

  /// `leadStatus` is the lead's category; `status` turns into "converted" once
  /// a closed lead has a booking. Visits only carry `status`.
  String get status => isClosed
      ? 'CLOSED'
      : _first([
          _m['leadStatus'],
          _m['status'],
        ]).toUpperCase().replaceAll('_', ' ');

  String get configuration => _first([_m['configuration'], _m['config']]);

  String get visitType {
    final t = _first([_m['visitType'], _m['interest']]);
    return t == 'VC' ? 'Video Call' : t;
  }

  String get visitDate => _date(_m['visitDate']);
  String get visitTime => _first([_m['visitTime']]);
  String get handledBy =>
      _first([_in('employeeId', 'name'), _m['employeeName']]);
  String get notes => _first([_m['notes']]);
  String get addedOn => _date(_m['createdAt']);
  String get closedOn => isClosed ? _date(_m['closedAt']) : '';

  /// The one date a card shows: the visit's, else when the lead was added.
  String get cardDate => _first([visitDate, addedOn, _date(_m['updatedAt'])]);
}

/// The tile colours are deep greens made for the cream surface; on the dark
/// theme the two darkest would vanish, so they turn into the text colour.
Color _readableAccent(BuildContext context, Color accent) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark && accent.computeLuminance() < 0.1
      ? theme.colorScheme.onSurface
      : accent;
}

/// Each lead status badge's own colour on the partner pages, so they can be
/// told apart at a glance: the tiles' green and red, and blue for Closed (its
/// tile's deep green reads the same as Interested).
abstract final class CpLeadStatusColors {
  static const interested = Color(0xFF2E7D32);
  static const notInterested = Color(0xFFC65B46);
  static const closed = Color(0xFF2F6690);

  /// The badge colour for [status], or null when it has none of its own.
  static Color? of(BuildContext context, String status) {
    final color = switch (status) {
      'INTERESTED' => interested,
      'NOT INTERESTED' => notInterested,
      'CLOSED' => closed,
      _ => null,
    };
    return color != null && Theme.of(context).brightness == Brightness.dark
        ? Color.lerp(color, Colors.white, 0.35)
        : color;
  }
}

/// Full page listing the leads behind a tapped Success Pipeline tile. It
/// fetches on open, so it includes status changes an admin made in the CRM.
/// Pull down to refresh; tap a card for the lead's details.
class CpTrackerLeadsScreen extends ConsumerStatefulWidget {
  const CpTrackerLeadsScreen({super.key, required this.category});

  final CpLeadCategory category;

  @override
  ConsumerState<CpTrackerLeadsScreen> createState() =>
      _CpTrackerLeadsScreenState();
}

class _CpTrackerLeadsScreenState extends ConsumerState<CpTrackerLeadsScreen> {
  bool _loading = true;
  bool _failed = false;
  List<dynamic> _leads = const [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<List<dynamic>> _request() async {
    final api = ref.read(apiClientProvider);
    final want = widget.category.status;
    if (want == null) {
      // VISITS = booked Site Visits / Video Calls (their own endpoint, every
      // visit counted whatever its status). limit 100 so the list matches the
      // tile (the default page size is 10).
      final res = await api
          .getCpVisits(limit: 100)
          .timeout(const Duration(seconds: 20));
      final body = res.data;
      if (body is! Map || body['status'] != true) throw StateError('visits');
      final data = body['data'];
      final visits = data is Map ? data['visits'] : null;
      return visits is List ? visits : const [];
    }
    // Backend: `?status=` returns exactly the leads the tile counts, so the
    // list is shown as it comes.
    final res = await api
        .getLeads(queryParameters: {'status': want, 'limit': 100})
        .timeout(const Duration(seconds: 20));
    final body = res.data;
    if (body is! Map || body['status'] != true) throw StateError('leads');
    final leads = body['data'];
    if (leads is! List) return const [];
    return [
      for (final l in leads)
        // A closed lead's own `status` moves on to "converted": without a
        // `leadStatus`, the list it came in says what it is.
        l is Map && (l['leadStatus'] ?? '').toString().trim().isEmpty
            ? {...l, 'leadStatus': want}
            : l,
    ];
  }

  Future<void> _fetch() async {
    // Rows already on screen stay visible while refreshing.
    try {
      final list = await _request();
      if (!mounted) return;
      setState(() {
        _leads = list;
        _failed = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _openLead(dynamic lead) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CpLeadDetailScreen(lead: lead, accent: widget.category.accent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _readableAccent(context, widget.category.accent);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _PageHeader(
              title: widget.category.title,
              // The number of rows below, once they are known.
              trailing: _loading || (_failed && _leads.isEmpty)
                  ? null
                  : _Pill(text: '${_leads.length}', color: accent),
            ),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          M4Theme.loaderGreen(context),
                        ),
                      ),
                    )
                  : RefreshIndicator.adaptive(
                      onRefresh: _fetch,
                      color: M4Theme.loaderGreen(context),
                      child: _leads.isEmpty
                          ? _message(
                              scheme,
                              _failed
                                  ? 'Could not load records. Pull down to retry.'
                                  : widget.category.emptyText,
                            )
                          : ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: EdgeInsets.fromLTRB(
                                20,
                                8,
                                20,
                                32 + MediaQuery.paddingOf(context).bottom,
                              ),
                              itemCount: _leads.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (_, i) =>
                                  _leadCard(_leads[i], scheme, accent),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(ColorScheme scheme, String text) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 96, horizontal: 32),
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }

  Widget _leadCard(dynamic raw, ColorScheme scheme, Color accent) {
    final lead = CpLeadInfo(raw);
    return Semantics(
      button: true,
      child: Material(
        color: scheme.onSurface.withValues(alpha: 0.02),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openLead(raw),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        lead.name.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    if (lead.status.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _Pill(
                        text: lead.status,
                        color:
                            CpLeadStatusColors.of(context, lead.status) ??
                            accent,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _metaRow(LucideIcons.home, lead.property, scheme),
                          if (lead.phone.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            _metaRow(LucideIcons.phone, lead.phone, scheme),
                          ],
                          if (lead.cardDate.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            _metaRow(
                              LucideIcons.calendar,
                              lead.cardDate,
                              scheme,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: scheme.onSurface.withValues(alpha: 0.45),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metaRow(IconData icon, String text, ColorScheme scheme) {
    return Row(
      children: [
        Icon(icon, size: 13, color: scheme.onSurface.withValues(alpha: 0.4)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface.withValues(alpha: 0.68),
            ),
          ),
        ),
      ],
    );
  }
}

/// Everything known about one lead or visit. Read only; a detail the record
/// does not carry is left out rather than shown blank.
class CpLeadDetailScreen extends StatelessWidget {
  const CpLeadDetailScreen({
    super.key,
    required this.lead,
    required this.accent,
  });

  final dynamic lead;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final info = CpLeadInfo(lead);
    final ink = _readableAccent(context, accent);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _PageHeader(title: 'LEAD DETAILS'),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  // The lead's name and status, then everything about the lead,
                  // all in one card with a line between the parts.
                  _detailsCard(scheme, [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: ink.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            LucideIcons.userCircle2,
                            size: 26,
                            color: ink,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                info.name.toUpperCase(),
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              if (info.status.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                _Pill(
                                  text: info.status,
                                  color:
                                      CpLeadStatusColors.of(
                                        context,
                                        info.status,
                                      ) ??
                                      ink,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    _section(scheme, 'CONTACT', [
                      ('PHONE', info.phone),
                      ('EMAIL', info.email),
                    ]),
                    _section(scheme, 'PROPERTY', [
                      ('PROPERTY', info.property),
                      ('CONFIGURATION', info.configuration),
                    ]),
                    _section(scheme, 'VISIT', [
                      ('TYPE', info.visitType),
                      ('DATE', info.visitDate),
                      ('TIME', info.visitTime),
                      ('HANDLED BY', info.handledBy),
                    ]),
                    _section(scheme, 'TIMELINE', [
                      ('ADDED ON', info.addedOn),
                      ('CLOSED ON', info.closedOn),
                    ]),
                    if (info.notes.isNotEmpty)
                      _titled(
                        scheme,
                        'NOTES',
                        Text(
                          info.notes,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            height: 1.5,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurface.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(ColorScheme scheme, {required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: child,
    );
  }

  /// One card holding the name and every section that has something to show,
  /// with a thin line between them.
  Widget _detailsCard(ColorScheme scheme, List<Widget?> sections) {
    final shown = sections.whereType<Widget>().toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return _card(
      scheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, section) in shown.indexed) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            section,
          ],
        ],
      ),
    );
  }

  Widget _titled(ColorScheme scheme, String title, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.gelasio(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }

  /// A titled section of [rows] that have a value; null when none has.
  Widget? _section(
    ColorScheme scheme,
    String title,
    List<(String, String)> rows,
  ) {
    final filled = rows.where((r) => r.$2.isNotEmpty).toList();
    if (filled.isEmpty) return null;
    return _titled(
      scheme,
      title,
      Column(
        children: [
          for (final (i, r) in filled.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.$1,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface.withValues(alpha: 0.62),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      r.$2,
                      textAlign: TextAlign.right,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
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
}

/// Back button, centred title, and an optional badge: the Success Pipeline
/// header's layout.
class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(LucideIcons.arrowLeft, size: 18),
                style: IconButton.styleFrom(
                  backgroundColor: scheme.onSurface.withValues(alpha: 0.05),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.gelasio(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
                letterSpacing: 1.5,
              ),
            ),
          ),
          // Same width as the back button's slot, so the title stays centred.
          SizedBox(
            width: 56,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
