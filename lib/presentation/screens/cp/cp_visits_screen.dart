import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/core/utils/cp_bookings.dart';
import 'package:m4_mobile/core/utils/ist_time.dart';
import 'package:m4_mobile/core/utils/partner_cache_key.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/m4_filter_dropdown.dart';

/// Web `/cp/visits` (`app/(cp)/cp/visits/page.tsx`) — "Performance Tracker":
/// two tabs, Visit Tracking (search + project filter + visit cards with a
/// status-update dropdown) and Payment Tracker (booking payment-progress
/// rings + notify-admin).
class CpVisitsScreen extends ConsumerStatefulWidget {
  const CpVisitsScreen({super.key, this.initialTab = 'visits', this.bookingId});

  /// 'visits' or 'payments' (a tapped commission pop-up opens the latter).
  final String initialTab;

  /// The booking a tapped commission answer is about: the Payment Tracker
  /// scrolls to it and outlines it.
  final String? bookingId;

  @override
  ConsumerState<CpVisitsScreen> createState() => _CpVisitsScreenState();
}

class _CpVisitsScreenState extends ConsumerState<CpVisitsScreen>
    with WidgetsBindingObserver {
  late String _activeTab = widget.initialTab; // 'visits' | 'payments'

  // Visit Tracking state
  bool _loading = true;
  String? _error;
  List<dynamic> _visits = [];
  int _page = 1;
  int _totalPages = 1;
  String _searchQuery = '';
  String _selectedProject = 'all';

  // Payment Tracker state
  bool _bookingsLoading = false;
  bool _checkingBookings = false;
  List<dynamic> _bookings = [];

  /// The visit whose new status is on its way.
  String? _updatingVisitId;

  /// On the card of [CpVisitsScreen.bookingId], to scroll to it once.
  final _targetKey = GlobalKey();
  bool _targetShown = false;

  /// The booking whose commission request is on its way.
  String? _requestingId;

  /// Goes up whenever the bookings are reloaded or a request is sent, so an
  /// answer asked for before that can't put older data back on the card.
  int _bookingsVersion = 0;

  /// Re-checks the bookings while the Payment Tracker is open, so the admin's
  /// answer shows up by itself (same cadence as the support chat).
  Timer? _bookingsTimer;

  /// Before it was kept per partner, one saved list served whoever signed in.
  static const _oldVisitsCacheKey = 'cp_visits_cache';

  String? get _visitsCacheKey =>
      partnerCacheKey(_oldVisitsCacheKey, ref.read(authProvider).user);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bookingsTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkBookings(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Show the last-loaded visits instantly, then refresh in the background —
      // so reopening the screen feels fast even when the backend is slow.
      await _loadCachedVisits();
      // Left the screen while the saved list was read: nothing to load.
      if (!mounted) return;
      _load();
      _loadBookings();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bookingsTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkBookings();
  }

  Future<void> _loadCachedVisits() async {
    try {
      final key = _visitsCacheKey;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_oldVisitsCacheKey);
      final cached = key == null ? null : prefs.getString(key);
      if (cached == null || !mounted || _visits.isNotEmpty) return;
      final list = jsonDecode(cached);
      if (list is List && list.isNotEmpty) {
        setState(() {
          _visits = list;
          _loading = false; // cache is shown; _load() still refreshes in bg
        });
      }
    } catch (_) {}
  }

  Future<void> _load({int page = 1, bool retried = false}) async {
    // The screen may have closed while a retry was waiting.
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Read now: whose visits these are, even if they sign out meanwhile.
      final cacheKey = _visitsCacheKey;
      final res = await ref
          .read(apiClientProvider)
          .getCpVisits(page: page, limit: 10)
          // The Dio client's receiveTimeout is 90s — far too long for a small
          // paginated list. Cap this at 15s so a slow/hung backend shows the
          // retry state fast instead of spinning "SYNCHRONIZING RECORDS...".
          .timeout(const Duration(seconds: 15));
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is Map) {
        final d = body['data'] as Map;
        final raw = d['visits'];
        _visits = raw is List ? List<dynamic>.from(raw) : [];
        _page = (d['page'] as num?)?.toInt() ?? page;
        _totalPages = (d['totalPages'] as num?)?.toInt() ?? 1;
        // Cache so the next open shows this list instantly.
        try {
          if (cacheKey != null) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(cacheKey, jsonEncode(_visits));
          }
        } catch (_) {}
      } else {
        _error = 'Could not load visits';
        _visits = [];
      }
    } on TimeoutException {
      // The backend can cold-start: the first request often times out while it
      // wakes up. Retry once automatically — it is usually warm + fast by now,
      // so the user doesn't have to tap "Retry".
      if (!retried) {
        return _load(page: page, retried: true);
      }
      _error = 'Taking longer than usual — please retry.';
      _visits = [];
    } on DioException catch (e) {
      _error = e.response?.data is Map
          ? (e.response!.data as Map)['message']?.toString()
          : e.message;
      _visits = [];
    } catch (e) {
      _error = e.toString();
      _visits = [];
    }
    if (mounted) setState(() => _loading = false);
  }

  /// All the partner's bookings, or null when they could not be read.
  Future<List<dynamic>?> _fetchBookings({
    void Function(List<dynamic> bookings)? onFirstPage,
  }) async {
    try {
      return await fetchAllCpBookings(
        ref.read(apiClientProvider),
        onFirstPage: onFirstPage,
        onScreen: () => _bookings,
      );
    } catch (_) {
      return null;
    }
  }

  bool _isTarget(dynamic b) {
    final id = widget.bookingId ?? '';
    return id.isNotEmpty && b is Map && b['_id']?.toString() == id;
  }

  /// Brings the notification's booking into view, the first time it is there.
  void _showTarget() {
    if (_targetShown || !_bookings.any(_isTarget)) return;
    _targetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _targetKey.currentContext;
      if (card == null || !card.mounted) return;
      Scrollable.ensureVisible(
        card,
        alignment: 0.2,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _loadBookings() async {
    final version = ++_bookingsVersion;
    if (!mounted) return;
    setState(() => _bookingsLoading = true);
    final next = await _fetchBookings(
      onFirstPage: (bookings) {
        // Something to look at already, unless there is a list on screen.
        if (!mounted || version != _bookingsVersion || _bookings.isNotEmpty) {
          return;
        }
        setState(() => _bookings = bookings);
        _showTarget();
      },
    );
    if (!mounted) return;
    setState(() {
      if (next != null && version == _bookingsVersion) _bookings = next;
      _bookingsLoading = false;
    });
    _showTarget();
  }

  /// Quiet re-check while the Payment Tracker is on screen: folds in whatever
  /// the admin changed and says so when a commission was approved or declined.
  Future<void> _checkBookings() async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted ||
        _activeTab != 'payments' ||
        _bookingsLoading ||
        _checkingBookings ||
        _requestingId != null ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final version = _bookingsVersion;
    _checkingBookings = true;
    final next = await _fetchBookings();
    _checkingBookings = false;
    if (!mounted || next == null || version != _bookingsVersion) return;

    final before = {for (final b in _bookings) b['_id']?.toString(): b};
    String? news;
    var approved = false;
    for (final b in next) {
      final old = before[b['_id']?.toString()];
      if (old == null) continue;
      final client = b['name']?.toString() ?? 'your client';
      if (b['isSanctioned'] == true && old['isSanctioned'] != true) {
        news = 'The admin approved your commission for $client.';
        approved = true;
      } else if (b['commissionDeclinedAt'] != null &&
          b['commissionDeclinedAt'] != old['commissionDeclinedAt']) {
        news =
            'The admin declined your commission request for $client. '
            'You can apply again.';
        approved = false;
      }
    }
    setState(() => _bookings = next);
    _showTarget();
    if (news != null) _showCommissionMessage(news, good: approved);
  }

  void _showCommissionMessage(String message, {required bool good}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: good
            ? const Color(0xFF163A2C)
            : const Color(0xFFC65B46),
        content: Text(message),
      ),
    );
  }

  /// Asks the admin for the commission on a fully paid booking.
  Future<void> _requestCommission(String bookingId) async {
    if (_requestingId != null) return;
    _bookingsVersion++;
    setState(() => _requestingId = bookingId);
    String? refusal;
    try {
      final res = await ref
          .read(apiClientProvider)
          .notifyAdminForSettlement(bookingId);
      final body = res.data;
      if (body is Map && body['status'] == true) {
        final data = body['data'];
        final sentAt = data is Map ? data['commissionRequestedAt'] : null;
        _bookings = [
          for (final b in _bookings)
            if (b['_id']?.toString() == bookingId)
              {
                ...b as Map,
                'commissionRequestedAt':
                    sentAt ?? DateTime.now().toUtc().toIso8601String(),
                'commissionDeclinedAt': null,
              }
            else
              b,
        ];
      } else {
        refusal =
            (body is Map ? body['message']?.toString() : null) ??
            'Could not send the request';
      }
    } catch (e) {
      refusal = friendlyApiError(e, fallback: 'Could not send the request');
    }
    if (!mounted) return;
    setState(() => _requestingId = null);
    _showCommissionMessage(
      refusal ?? 'Commission request sent. The admin has been notified.',
      good: refusal == null,
    );
    // Refused: the booking has moved on (approved or already requested, say),
    // so show where it stands now.
    if (refusal != null) _loadBookings();
  }

  /// Where a booking's commission stands, in the website's words.
  static String _commissionNote(dynamic b, int progress) {
    String? day(String key) {
      final date = DateTime.tryParse(b[key]?.toString() ?? '');
      return date == null
          ? null
          : DateFormat('d MMM yyyy').format(istWallClock(date));
    }

    if (b['isSanctioned'] == true) {
      return 'The admin approved your commission for this client';
    }
    if (b['commissionRequestedAt'] != null) {
      final sent = day('commissionRequestedAt');
      return '${sent == null ? 'Request sent' : 'Sent on $sent'}'
          ' · the admin has been notified';
    }
    if (progress < 100) {
      return "Opens when the client's payment reaches 100% (now $progress%)";
    }
    final declined = day('commissionDeclinedAt');
    return declined == null
        ? 'Client payment is 100% · ask the admin for your commission'
        : 'Your last request was declined on $declined · you can apply again';
  }

  /// A backend status code in plain words: NOT_INTERESTED → "Not Interested".
  static String _statusLabel(String code) => code
      .split(RegExp(r'[_\s]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');

  Future<void> _patchStatus(String id, String status) async {
    if (_updatingVisitId != null) return;
    setState(() => _updatingVisitId = id);
    try {
      final res = await ref
          .read(apiClientProvider)
          .patchCpVisitStatus(id, status);
      final body = res.data;
      if (body is Map && body['status'] == true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF163A2C),
              content: Text('Status updated to ${_statusLabel(status)}'),
            ),
          );
        }
        await _load(page: _page);
      } else {
        final msg = body is Map ? body['message']?.toString() : null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFC65B46),
              content: Text(msg ?? 'Update failed'),
            ),
          );
          await _load(page: _page);
        }
      }
    } on DioException catch (e) {
      // The server's own message when it sends one.
      final m = friendlyApiError(e, fallback: 'Could not update the status');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(m),
          ),
        );
        // Refused (400): the deal was closed or the client became an M4 lead
        // meanwhile, so what the card shows is out of date.
        if (e.response?.statusCode == 400) await _load(page: _page);
      }
    } finally {
      if (mounted) setState(() => _updatingVisitId = null);
    }
  }

  String _projectTitle(dynamic visit) {
    final p = visit['projectId'];
    if (p is Map)
      return p['title']?.toString() ?? p['name']?.toString() ?? 'M4 Property';
    return 'M4 Property';
  }

  String _employeeName(dynamic visit) {
    if (visit is! Map) return 'Self';
    // A populated employeeId ref carries the picked employee's name.
    final e = visit['employeeId'];
    if (e is Map) {
      final n = e['name']?.toString();
      if (n != null && n.trim().isNotEmpty) return n;
    }
    // A visit may have no employeeId (a "+ Other" typed-in handler) — then the
    // name lives in the top-level employeeName field.
    final name = visit['employeeName']?.toString();
    if (name != null && name.trim().isNotEmpty) return name;
    return 'Self';
  }

  String _visitId(dynamic visit) {
    final id = visit['_id'];
    return id?.toString() ?? '';
  }

  // Web parity: `projectNames = ["all", ...new Set(visits.map(title))]`.
  List<String> _projectNames() {
    final names = <String>{};
    for (final v in _visits) {
      final t = _projectTitle(v);
      if (t.isNotEmpty) names.add(t);
    }
    // Names come from the visits on screen: keep the chosen one listed on a
    // page that has none of its visits, so the filter still shows what is on.
    if (_selectedProject != 'all') names.add(_selectedProject);
    return ['all', ...names];
  }

  // Web parity: client-side search + project filter.
  List<dynamic> _filteredVisits() {
    final query = _searchQuery.toLowerCase().trim();
    return _visits.where((v) {
      final matchesSearch =
          query.isEmpty ||
          (v['clientName']?.toString() ?? '').toLowerCase().contains(query) ||
          _projectTitle(v).toLowerCase().contains(query) ||
          _visitId(v).toLowerCase().contains(query);
      final matchesProject =
          _selectedProject == 'all' || _projectTitle(v) == _selectedProject;
      return matchesSearch && matchesProject;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = _filteredVisits();

    return Scaffold(
      backgroundColor: scheme.surface,
      extendBody: true,
      bottomNavigationBar: CpBottomNav(
        currentIndex:
            -1, // Sub-page: No main tab highlighted to match web parity
        onTap: (i) {
          // Canonical CP nav: route back to the shell and let
          // cpNavigationIndexProvider pick the tab (matches every other CP
          // screen). The old bespoke switch pointed at /cp/home and
          // /cp/profile, which are not registered routes -> "Page Not Found".
          context.go('/home');
          ref.read(cpNavigationIndexProvider.notifier).state = i;
        },
      ),
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
          children: [
            const SizedBox(height: 8),
            _buildHeader(scheme),
            const SizedBox(height: 20),
            _buildTabs(scheme),
            const SizedBox(height: 20),
            if (_activeTab == 'visits')
              _buildVisitTracking(scheme, filtered)
            else
              _buildPaymentTracker(scheme),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Header: back button, purple dot + "PERFORMANCE TRACKER", refresh (web
  // `SectionHeader`).
  // ---------------------------------------------------------------------
  Widget _buildHeader(ColorScheme scheme) {
    final busy = _loading || _bookingsLoading;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          onPressed: () => context.pop(),
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: Icon(
              LucideIcons.arrowLeft,
              size: 16,
              color: scheme.onSurface,
            ),
          ),
        ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'PERFORMANCE TRACKER',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: () {
            _load(page: _page);
            _loadBookings();
          },
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: busy
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : Icon(
                    LucideIcons.refreshCw,
                    size: 16,
                    color: scheme.onSurface,
                  ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Tabs: "VISIT TRACKING" / "PAYMENT TRACKER" segmented control (web
  // `TabsList`).
  // ---------------------------------------------------------------------
  Widget _buildTabs(ColorScheme scheme) {
    Widget tab(String key, String label) {
      final active = _activeTab == key;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            setState(() => _activeTab = key);
            _checkBookings();
          },
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? scheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
                color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          tab('visits', 'VISIT TRACKING'),
          tab('payments', 'PAYMENT TRACKER'),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Visit Tracking tab
  // ---------------------------------------------------------------------
  Widget _buildVisitTracking(ColorScheme scheme, List<dynamic> filtered) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchAndFilter(scheme),
        const SizedBox(height: 20),
        if (_loading && _visits.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 60),
            child: Center(
              child: Column(
                children: [
                  CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                    strokeWidth: 2,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'SYNCHRONIZING RECORDS...',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => _load(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (filtered.isEmpty)
          _buildEmptyState(scheme)
        else
          ...filtered.map((v) => _buildVisitCard(scheme, v)),
        if (_totalPages > 1) _buildPagination(scheme),
      ],
    );
  }

  Widget _buildSearchAndFilter(ColorScheme scheme) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              textAlignVertical: TextAlignVertical.center,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                hintText: 'Search Visits',
                hintStyle: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface.withValues(alpha: 0.62),
                  letterSpacing: 1.0,
                ),
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 18,
                  color: scheme.onSurface.withValues(alpha: 0.5),
                ),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Property filter — the app's shared filter dropdown. Capped so the
        // search field keeps its room; a long name shortens on the pill.
        M4FilterDropdown<String>(
          value: _selectedProject,
          heading: 'FILTER BY PROPERTY',
          radius: 18,
          maxWidth: (MediaQuery.sizeOf(context).width - 40) * 0.54,
          markOnPill: false,
          options: [
            for (final n in _projectNames())
              M4FilterOption(
                value: n,
                label: n == 'all' ? 'All Properties' : n,
                icon: n == 'all'
                    ? LucideIcons.layoutGrid
                    : LucideIcons.building2,
              ),
          ],
          onChanged: (v) => setState(() => _selectedProject = v),
        ),
      ],
    );
  }

  Widget _buildVisitCard(ColorScheme scheme, dynamic v) {
    final status = v is Map && CpLeadInfo(v).isClosed
        ? 'CLOSED'
        : (v['status'] ?? '').toString();
    final dateStr = v['visitDate'] != null
        ? DateFormat('MMM d, y')
              .format(DateTime.parse(v['visitDate'].toString()).toLocal())
              .toUpperCase()
        : '—';
    final shortId = _visitId(v).length >= 6
        ? _visitId(v).substring(_visitId(v).length - 6).toUpperCase()
        : _visitId(v).toUpperCase();
    final phone = v['clientPhone']?.toString();
    final email = v['clientEmail']?.toString();
    // New fields from GET /api/cp/visits.
    final visitType = (v['visitType'] ?? '').toString().trim();
    final visitTime = (v['visitTime'] ?? '').toString().trim();
    // The 3-month rule: a lead whose status does not change for 3 months
    // becomes an M4 lead, which the partner can no longer change.
    final m4Lead = v is Map && v['m4Lead'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: scheme.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.07)
              : scheme.outlineVariant.withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: scheme.brightness == Brightness.dark ? 0.35 : 0.08,
            ),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: date + visit id, status badge
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(
                  LucideIcons.calendar,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dateStr,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'VISIT ID: $shortId',
                      style: GoogleFonts.inter(
                        fontSize: 8,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _statusChip(scheme, status),
                  if (m4Lead) ...[
                    const SizedBox(height: 4),
                    _m4LeadChip(scheme),
                  ],
                ],
              ),
            ],
          ),
          if (_ownershipNote(scheme, v, m4Lead) case final note?) ...[
            const SizedBox(height: 14),
            note,
          ],
          const SizedBox(height: 16),
          // 2x2 detail grid
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _detailCell(
                    scheme,
                    label: 'LEAD CLIENT',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (v['clientName'] ?? 'Client')
                              .toString()
                              .toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          phone ?? email ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _detailCell(
                    scheme,
                    label: 'HANDLED BY',
                    alignEnd: true,
                    child: Text(
                      _employeeName(v).toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _detailCell(
                  scheme,
                  label: 'PROPERTY FOCUS',
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.building2,
                        size: 14,
                        color: scheme.primary.withValues(alpha: 0.5),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _projectTitle(v).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _detailCell(
                  scheme,
                  label: 'CONFIGURATION',
                  alignEnd: true,
                  child: Text(
                    (v['configuration'] ?? 'N/A').toString().toUpperCase(),
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
          // New fields: visit type (Site Visit / Video Call) and visit time.
          // Only shown when the visit carries them, so older visits are
          // unchanged.
          if (visitType.isNotEmpty || visitTime.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _detailCell(
                    scheme,
                    label: 'VISIT TYPE',
                    child: Row(
                      children: [
                        Icon(
                          visitType.toLowerCase().contains('video')
                              ? LucideIcons.video
                              : LucideIcons.mapPin,
                          size: 14,
                          color: scheme.primary.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            (visitType.isEmpty ? 'N/A' : visitType)
                                .toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _detailCell(
                    scheme,
                    label: 'VISIT TIME',
                    alignEnd: true,
                    child: Text(
                      visitTime.isEmpty ? 'N/A' : visitTime.toUpperCase(),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          // Visit notes — read-only for the CP (the deck keeps notes
          // admin-controlled; the CP sees what was entered, capped at two
          // lines so long notes can't blow up the card).
          if ((v['notes'] ?? '').toString().trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: scheme.onSurface.withValues(alpha: 0.06),
                ),
              ),
              child: Text(
                (v['notes'] ?? '').toString().trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          // Footer actions
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  _iconAction(
                    scheme,
                    LucideIcons.phone,
                    phone != null && phone.isNotEmpty
                        ? () => _contact('tel', phone)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  _iconAction(
                    scheme,
                    LucideIcons.messageSquare,
                    phone != null && phone.isNotEmpty
                        ? () => _contact('sms', phone)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  _iconAction(
                    scheme,
                    LucideIcons.mail,
                    email != null && email.isNotEmpty
                        ? () => _contact('mailto', email)
                        : null,
                  ),
                ],
              ),
              // An M4 lead is the M4 team's now: no status change, no booking.
              if (m4Lead)
                const SizedBox.shrink()
              else if (status == 'CLOSED')
                FilledButton(
                  onPressed: () => context.push('/cp/booking/my-bookings'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  child: Text(
                    'VIEW BOOKING',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                    ),
                  ),
                )
              else
                // Shrinks on a very narrow phone instead of running past the
                // card's edge.
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: _updateStatusMenu(scheme, v, status),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Website: "M4 lead since <date>: ..." on an M4 lead, else
  /// "Yours until <date>. ..." when the server sends partnerUntil.
  Widget? _ownershipNote(ColorScheme scheme, dynamic v, bool m4Lead) {
    String? date(dynamic raw) {
      final dt = raw == null ? null : DateTime.tryParse(raw.toString());
      return dt == null ? null : DateFormat('d MMM yyyy').format(dt.toLocal());
    }

    final String text;
    if (m4Lead) {
      final since = date(v['m4LeadSince']);
      text =
          '${since == null ? 'M4 lead' : 'M4 lead since $since'}: its status '
          "didn't change for 3 months, so the M4 team handles this client "
          'now. It stays in your history.';
    } else if (date(v['partnerUntil']) case final until?) {
      text =
          'Yours until $until. If its status doesn\'t change by then, it '
          'becomes an M4 lead.';
    } else {
      return null;
    }
    final isDark = scheme.brightness == Brightness.dark;
    final ink = m4Lead
        ? (isDark ? Color.lerp(_m4Orange, Colors.white, 0.28)! : _m4Orange)
        : scheme.onSurfaceVariant;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: m4Lead
            ? _m4Orange.withValues(alpha: isDark ? 0.14 : 0.06)
            : scheme.onSurface.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: m4Lead
              ? _m4Orange.withValues(alpha: isDark ? 0.40 : 0.22)
              : scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          height: 1.45,
          color: ink,
        ),
      ),
    );
  }

  static const _m4Orange = Color(0xFFEA580C);

  Widget _m4LeadChip(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(_m4Orange, Colors.white, 0.28)! : _m4Orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _m4Orange.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _m4Orange.withValues(alpha: isDark ? 0.45 : 0.30),
        ),
      ),
      child: Text(
        'M4 LEAD',
        style: GoogleFonts.inter(
          fontSize: 7,
          fontWeight: FontWeight.w600,
          color: fg,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _detailCell(
    ColorScheme scheme, {
    required String label,
    required Widget child,
    bool alignEnd = false,
  }) {
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 7,
            fontWeight: FontWeight.w600,
            letterSpacing: 1,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.68),
          ),
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }

  // Opens the phone dialer (tel:), SMS composer (sms:) or e-mail client
  // (mailto:) for the client. Digits are stripped of spaces/formatting so the
  // dialer receives a clean number.
  Future<void> _contact(String scheme, String raw) async {
    final value = scheme == 'mailto'
        ? raw.trim()
        : raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (value.isEmpty) return;
    final uri = Uri(scheme: scheme, path: value);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text('No app found to open $scheme'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFC65B46),
            content: Text('Could not open'),
          ),
        );
      }
    }
  }

  Widget _iconAction(ColorScheme scheme, IconData icon, VoidCallback? onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Icon(
            icon,
            size: 16,
            color: onTap != null
                ? scheme.onSurfaceVariant
                : scheme.onSurfaceVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }

  /// The partner may switch between the two as often as needed, until the
  /// deal is closed (backend, Dec 16). The current one carries a check.
  Widget _updateStatusMenu(ColorScheme scheme, dynamic v, String status) {
    final id = _visitId(v);
    final updating = _updatingVisitId == id;
    return PopupMenuButton<String>(
      enabled: _updatingVisitId == null,
      onSelected: (val) {
        if (val != status) _patchStatus(id, val);
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (context) => [
        for (final (value, label, color) in [
          ('INTERESTED', 'Interested', CpLeadStatusColors.interested),
          ('NOT_INTERESTED', 'Not Interested', CpLeadStatusColors.notInterested),
        ])
          PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                if (value == status)
                  Icon(LucideIcons.check, size: 14, color: color),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'UPDATE STATUS',
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(width: 6),
            if (updating)
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator.adaptive(
                  strokeWidth: 1.5,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    M4Theme.loaderGreen(context),
                  ),
                ),
              )
            else
              Icon(
                LucideIcons.moreVertical,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme scheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 40),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Icon(
            LucideIcons.clock,
            size: 32,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 16),
          Text(
            'NO RECORDS FOUND MATCHING YOUR SEARCH',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.68),
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPagination(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: _page > 1 ? () => _load(page: _page - 1) : null,
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 18,
              color: _page > 1
                  ? scheme.onSurface
                  : scheme.onSurface.withValues(alpha: 0.2),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'PAGE $_page / $_totalPages',
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            onPressed: _page < _totalPages
                ? () => _load(page: _page + 1)
                : null,
            icon: Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: _page < _totalPages
                  ? scheme.onSurface
                  : scheme.onSurface.withValues(alpha: 0.2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(ColorScheme scheme, String status) {
    final isDark = scheme.brightness == Brightness.dark;
    Color base;
    String label;
    switch (status) {
      case 'NEW':
        base = const Color(0xFF0C312B); // blue
        label = 'NEW VISIT';
        break;
      case 'INTERESTED':
        base = CpLeadStatusColors.interested;
        label = 'INTERESTED';
        break;
      case 'NOT_INTERESTED':
        base = CpLeadStatusColors.notInterested;
        label = 'NOT INTERESTED';
        break;
      case 'CLOSED':
        base = CpLeadStatusColors.closed;
        label = 'CLOSED / BOOKING';
        break;
      default:
        base = scheme.onSurfaceVariant;
        label = _statusLabel(status).toUpperCase();
    }
    final fg = isDark ? Color.lerp(base, Colors.white, 0.28)! : base;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: base.withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: base.withValues(alpha: isDark ? 0.45 : 0.30)),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 7,
          fontWeight: FontWeight.w600,
          color: fg,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Payment Tracker tab: booking payment-progress rings + notify-admin.
  // ---------------------------------------------------------------------
  Widget _buildPaymentTracker(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.2),
                ),
              ),
              child: Icon(LucideIcons.wallet, size: 18, color: scheme.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PAYMENT TRACKER',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'SETTLEMENT & COMMISSION STATUS',
                    style: GoogleFonts.inter(
                      fontSize: 7,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
            if (_bookings.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.25),
                  ),
                  color: scheme.primary.withValues(alpha: 0.06),
                ),
                child: Text(
                  '${_bookings.length} TOTAL',
                  style: GoogleFonts.inter(
                    fontSize: 8,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                    color: scheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        if (_bookingsLoading && _bookings.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 60),
            child: Center(
              child: Column(
                children: [
                  CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                    strokeWidth: 2,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'LOADING FINANCIAL LOGS...',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (_bookings.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 50),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.02),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.3),
                style: BorderStyle.solid,
              ),
            ),
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Icon(
                    LucideIcons.wallet,
                    size: 26,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'ZERO FINANCIAL LOGS DETECTED',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          )
        else
          ..._bookings.map((b) => _buildBookingCard(scheme, b)),
      ],
    );
  }

  Widget _buildBookingCard(ColorScheme scheme, dynamic b) {
    final progress = (b['paymentProgress'] is num)
        ? (b['paymentProgress'] as num).toInt().clamp(0, 100)
        : 0;
    final isReady = progress >= 100;
    final sanctioned = b['isSanctioned'] == true;
    final id = (b['_id'] ?? '').toString();
    final sending = _requestingId == id;
    // The server refuses a request for a commission that is already approved or
    // already asked for, so the bell is live only when neither is true.
    final canRequest =
        isReady && !sanctioned && b['commissionRequestedAt'] == null;
    final projectTitle =
        (b['project'] is Map ? b['project']['title'] : null)?.toString() ??
        'Property Name';
    final clientName = b['name']?.toString() ?? 'Client Name';
    final accent = isReady ? Colors.green : scheme.primary;
    final target = _isTarget(b);

    return Container(
      key: target ? _targetKey : null,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isReady
            ? (scheme.brightness == Brightness.dark
                  ? const Color(0xFF141B3A)
                  : const Color(0xFFF4EFE3))
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          width: target ? 2 : 1,
          color: target
              ? M4Theme.loaderGreen(context)
              : isReady
              ? const Color(0xFF163A2C).withValues(alpha: 0.35)
              : (scheme.brightness == Brightness.dark
                    ? Colors.white.withValues(alpha: 0.07)
                    : scheme.outlineVariant.withValues(alpha: 0.55)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: scheme.brightness == Brightness.dark ? 0.35 : 0.08,
            ),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CircularProgressIndicator(
                        value: progress / 100.0,
                        strokeWidth: 4,
                        strokeCap:
                            StrokeCap.round, // web: strokeLinecap="round"
                        color: accent,
                        backgroundColor: scheme.onSurface.withValues(
                          alpha: 0.08,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        '$progress%',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            projectTitle.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        if (isReady)
                          const Icon(
                            LucideIcons.check,
                            size: 14,
                            color: Colors.green,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Client: ${clientName.toString().toUpperCase()}',
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color: (sanctioned ? Colors.green : Colors.amber)
                            .withValues(alpha: 0.1),
                        border: Border.all(
                          color: (sanctioned ? Colors.green : Colors.amber)
                              .withValues(alpha: 0.2),
                        ),
                      ),
                      child: Text(
                        sanctioned ? 'SANCTIONED' : 'PENDING SANCTION',
                        style: GoogleFonts.inter(
                          fontSize: 7,
                          fontWeight: FontWeight.w600,
                          color: sanctioned
                              ? Colors.green
                              : Colors.amber.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: canRequest,
                label: sanctioned
                    ? 'Commission approved'
                    : canRequest
                    ? 'Apply for commission'
                    : b['commissionRequestedAt'] != null
                    ? 'Commission requested'
                    : 'Commission not open yet',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: canRequest && !sending
                        ? () => _requestCommission(id)
                        : null,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: canRequest
                            ? scheme.onSurface
                            : sanctioned
                            ? Colors.green.withValues(alpha: 0.1)
                            : scheme.surfaceContainerHighest.withValues(
                                alpha: 0.5,
                              ),
                        borderRadius: BorderRadius.circular(16),
                        border: canRequest
                            ? null
                            : Border.all(
                                color: sanctioned
                                    ? Colors.green.withValues(alpha: 0.2)
                                    : scheme.outlineVariant.withValues(
                                        alpha: 0.4,
                                      ),
                              ),
                      ),
                      child: sending
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.surface,
                              ),
                            )
                          : Icon(
                              sanctioned
                                  ? LucideIcons.checkCircle2
                                  : LucideIcons.bellRing,
                              size: 20,
                              color: canRequest
                                  ? scheme.surface
                                  : sanctioned
                                  ? Colors.green
                                  : scheme.onSurfaceVariant.withValues(
                                      alpha: 0.35,
                                    ),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.only(top: 14),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: sanctioned
                        ? Colors.green
                        : canRequest
                        ? Colors.amber
                        : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _commissionNote(b, progress).toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 8,
                      fontWeight: FontWeight.w600,
                      color: canRequest
                          ? Colors.amber.shade800
                          : scheme.onSurfaceVariant,
                      letterSpacing: 0.4,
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
