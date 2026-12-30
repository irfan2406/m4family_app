import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/selection_display.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/screens/custom_views/allotted_flat_gate.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_showcase.dart';
import 'package:m4_mobile/presentation/widgets/flat_locked_dialog.dart';
import 'package:m4_mobile/presentation/widgets/side_menu_button.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/menu_navigation.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_confirm_dialog.dart';
import 'package:m4_mobile/presentation/providers/my_custom_views_provider.dart';

/// The customer shell's My Custom Views tab (see MainShell).
const _myCustomViewsTab = 7;

/// How many materials [selections] holds, counted as the Finalise summary
/// lists them: a named option per room and category, or a named option on
/// its own.
int _chosenMaterialCount(Map selections) {
  var count = 0;
  selections.forEach((key, val) {
    if (key == 'space' || key == 'spaces' || key == 'status') return;
    if (val is Map && val['_id'] == null && val['name'] == null) {
      for (final opt in val.values) {
        if (opt is Map && opt['name'] != null) count++;
      }
    } else if (val is Map && val['name'] != null) {
      count++;
    }
  });
  return count;
}

class CustomViewsScreen extends ConsumerStatefulWidget {
  const CustomViewsScreen({super.key});

  @override
  ConsumerState<CustomViewsScreen> createState() => _CustomViewsScreenState();
}

class _CustomViewsScreenState extends ConsumerState<CustomViewsScreen> {
  /// True while a save is in flight, so repeat taps cannot stack requests.
  bool _saving = false;

  /// Where the wizard (or the allotted-flat card) starts, for the page button.
  final _wizardKey = GlobalKey();

  /// The confirm popup is open, so quick repeated taps open one.
  bool _confirming = false;

  /// CONFIRM SELECTIONS: asks first, then saves and shows how it went. Once
  /// saved, the wizard closes to My Custom Views, never back to the
  /// materials.
  Future<void> _confirmSelections() async {
    if (_saving || _confirming) return;
    _confirming = true;
    try {
      final chosen = _chosenMaterialCount(
        ref.read(customViewsSelectionsProvider),
      );
      if (chosen == 0) {
        // Website rule: nothing is sent without at least one material.
        await showNoMaterialsSelectedDialog(context);
        if (mounted) {
          ref.read(customViewsStepProvider.notifier).state =
              kFirstCustomViewsStep;
        }
        return;
      }
      final saved = await confirmAndSaveSelections(
        context,
        details: _confirmDetails(chosen),
        save: _saveSelections,
      );
      if (saved && mounted) _leaveAfterSave();
    } finally {
      _confirming = false;
    }
  }

  /// The flat being saved and how many materials, for the confirm popup.
  List<(String, String)> _confirmDetails(int materials) {
    String? shown(Object? value) {
      final text = value?.toString().trim() ?? '';
      return text.isEmpty || text.toUpperCase() == 'N/A' ? null : text;
    }

    final projectId = ref.read(customViewsProjectProvider);
    String? property;
    for (final project in ref.read(projectsProvider).valueOrNull ?? const []) {
      if (project is Map && project['_id'] == projectId) {
        property = shown(project['title']);
        break;
      }
    }
    return [
      if (property != null) ('Property', property),
      if (shown(ref.read(customViewsUnitNumberProvider)) case final unit?)
        ('Unit No.', unit),
      if (shown(ref.read(customViewsUnitProvider)) case final config?)
        ('Config', config),
      if (shown(ref.read(customViewsBlockProvider)) case final block?)
        ('Block / Tower', block),
      if (shown(ref.read(customViewsWingProvider)) case final wing?)
        ('Wing', wing),
      ('Materials', '$materials selected'),
    ];
  }

  /// Sends the selections (POST /api/custom-views). Never throws: a refusal
  /// comes back with the server's own reason.
  Future<CustomViewsSaveResult> _saveSelections() async {
    setState(() => _saving = true);
    try {
      final apiClient = ref.read(apiClientProvider);
      final auth = ref.read(authProvider);
      final selections = ref.read(customViewsSelectionsProvider);

      // The Select Space step was removed, so `space` is derived from the rooms
      // shown as tabs in the materials step (the project's own rooms, or the
      // four defaults). The server requires a non-empty `space`, so always send
      // every room joined with ", ". A resumed draft that already carries its
      // own `spaces` list is honoured first.
      final config = ref.read(currentCustomViewsConfigProvider);
      final draftSpaces = selections['spaces'] is List
          ? List<String>.from(selections['spaces'] as List)
          : const <String>[];
      final rooms = draftSpaces.isNotEmpty ? draftSpaces : customViewRooms(config);
      final space = rooms.isNotEmpty ? rooms.join(', ') : 'Full Unit';

      // Mirror the rooms + joined space back into the selections payload so the
      // saved record stays consistent (history/logs read these back).
      final selectionsPayload = Map<String, dynamic>.from(selections);
      selectionsPayload['spaces'] = rooms;
      selectionsPayload['space'] = space;

      // Backend spec (3 Dec 2026): an "Allocation" flat is identified by
      // allocationId, a "Booking"/"Investor" flat by bookingId. Send whichever
      // this unit carries; the booking payload is unchanged when there is no
      // allocationId.
      final allocationId = ref.read(customViewsAllocationIdProvider);
      final bookingId = ref.read(customViewsBookingIdProvider);

      final response = await apiClient.submitCustomViews({
        'project': ref.read(customViewsProjectProvider),
        'unitType': ref.read(customViewsUnitProvider),
        'unitNumber': ref.read(customViewsUnitNumberProvider),
        'block': ref.read(customViewsBlockProvider),
        'wing': ref.read(customViewsWingProvider),
        if (allocationId != null && allocationId.isNotEmpty)
          'allocationId': allocationId
        else
          'bookingId': bookingId,
        'space': space,
        'selections': selectionsPayload,
        'guestName': auth.identifier ?? 'App Guest',
        'guestPhone': 'N/A',
        'guestEmail': 'app@m4family.com',
        'status': 'SUBMITTED',
      });

      final data = response.data;
      if (data is Map && data['status'] == true) {
        // My Custom Views, when already loaded, shows the flat's new status.
        if (mounted && ref.exists(myCustomViewsProvider)) {
          unawaited(ref.read(myCustomViewsProvider.notifier).fetchAll());
        }
        // Web parity: how many more changes the server now allows.
        return CustomViewsSaveResult.saved(note: remainingEditsNote(data));
      }
      // A 200 that still reports a failure used to do nothing at all: no
      // notice, no state change, the button just looked dead.
      final message = data is Map ? data['message']?.toString().trim() : null;
      return CustomViewsSaveResult.failed(
        message == null || message.isEmpty
            ? 'Failed to save selections.'
            : message,
      );
    } catch (e) {
      // 403 CUSTOM_VIEWS_CLOSED: the server has turned Custom Views off — re-read
      // the config so the screen flips to the "not available" state.
      if (mounted && isCustomViewsClosedError(e)) {
        ref.invalidate(customizationPageProvider);
      }
      // Say what the server said, rather than one opaque line for every
      // possible cause.
      return CustomViewsSaveResult.failed(
        friendlyApiError(e, fallback: 'Failed to save selections.'),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// After a save: on to My Custom Views (the website's "Back to Dashboard"),
  /// which shows the flat's new status. The flat is closed, so the next visit
  /// opens it afresh with the server's checks; that happens out of sight, not
  /// as a flash of another step.
  void _leaveAfterSave() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      // Opened as its own page (from My Custom Views): back there, and the
      // flat is closed once this page has gone (as closeAllottedUnit does).
      final container = ProviderScope.containerOf(context, listen: false);
      final route = ModalRoute.of(context);
      void closeFlat() {
        container.read(customViewsBookingIdProvider.notifier).state = null;
        container.read(customViewsAllocationIdProvider.notifier).state = null;
      }

      navigator.pop();
      if (route != null) {
        // Completes once the page's closing animation is over.
        route.completed.whenComplete(closeFlat);
      } else {
        closeFlat();
      }
      return;
    }
    // The customer shell's Custom Views tab. Stepping back first keeps the
    // finished wizard out of the Back history; tabs change at once, so the
    // closed flat is never seen.
    ShellBackScope.goBack(context);
    if (ref.read(navigationProvider) != _myCustomViewsTab) {
      ref.read(navigationProvider.notifier).state = _myCustomViewsTab;
    }
    closeAllottedUnit(ref);
  }

  @override
  void initState() {
    super.initState();
    // A customer with a single allotted flat goes straight to it.
    ref.listenManual(
      allottedUnitsProvider,
      (_, _) => Future.microtask(_openOnlyFlat),
      fireImmediately: true,
    );
    // Admin Panel edits must show the next time this screen opens, so a copy
    // fetched earlier in the session is re-read instead of reused. Checked
    // here, before the first build loads anything: the very first open has
    // nothing cached and just loads normally (no second fetch).
    final cached =
        ref.exists(allottedUnitsProvider) &&
            ref.read(allottedUnitsProvider).hasValue ||
        ref.exists(customizationPageProvider) ||
        ref.exists(customizationOptionsProvider) ||
        ref.exists(customViewsConfigProvider);
    if (cached) {
      Future.microtask(() {
        if (mounted) _reload();
      });
    }
  }

  // Web parity: same hero asset web uses (custom_view_1.png).
  Widget _bundledBanner(BuildContext context) => Image.asset(
    'assets/custom_view_1.png',
    fit: BoxFit.cover,
    errorBuilder: (context, error, stackTrace) => Container(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.05),
    ),
  );

  /// Re-reads the admin's Custom Views data and the user's allotted flats (an
  /// allotment made or cancelled by the admin must show on the next open).
  Future<void> _reload() async {
    ref.invalidate(allottedUnitsProvider);
    // The Showcase pictures shown when no flat is allotted.
    ref.invalidate(customViewsShowcaseProvider);
    await reloadCustomViewsData(ref);
    try {
      await ref.read(allottedUnitsProvider.future);
    } catch (_) {
      // The flat card shows the failure with a retry button.
    }
  }

  /// Web parity: with one allotted flat and none open yet, open it.
  void _openOnlyFlat() {
    if (!mounted || ref.read(customViewsIsAllottedProvider)) return;
    final flats = ref.read(allottedUnitsProvider).valueOrNull;
    if (flats == null || flats.length != 1) return;
    // A locked flat stays on the card, where a tap says why. Never asks the
    // server for another change by itself: that request notifies M4 Family.
    final limits = currentCustomViewsLimits(ref);
    if (allottedUnitLock(flats.single, limits) != null) return;
    _openFlat(flats.single);
  }

  bool _checkingFlat = false;

  Future<void> _openFlat(Map<String, dynamic> flat) async {
    // The website's rule: with every allowed change used, ask the server
    // (want-change); then the admin's days window.
    if (_checkingFlat) return;
    _checkingFlat = true;
    final limits = currentCustomViewsLimits(ref);
    final AllottedUnitCheck check;
    try {
      check = await checkAllottedUnit(ref.read(apiClientProvider), flat, limits);
    } finally {
      _checkingFlat = false;
    }
    if (!mounted) return;
    if (check.lock != null) {
      await showFlatLockedDialog(
        context,
        unit: flat,
        lock: check.lock!,
        limits: limits,
        message: check.message,
      );
      return;
    }
    openAllottedUnit(ref, flat);
    await _resumeSavedSelections(flat);
  }

  String? get _openFlatId =>
      ref.read(customViewsAllocationIdProvider) ??
      ref.read(customViewsBookingIdProvider);

  /// Web parity: brings back what was already saved for this flat.
  Future<void> _resumeSavedSelections(Map<String, dynamic> flat) async {
    final flatId = allottedUnitId(flat);
    try {
      final res = await ref.read(apiClientProvider).getMyCustomViews();
      final data = res.data;
      final sel = savedSelectionsForFlat(
        data is Map ? data['data'] : data,
        flat,
      );
      if (sel == null) return;

      // The user may have moved on while this loaded: theirs wins.
      if (!mounted ||
          _openFlatId != flatId ||
          ref.read(customViewsSelectionsProvider).isNotEmpty) {
        return;
      }
      ref.read(customViewsSelectionsProvider.notifier).state = sel;
    } catch (_) {
      // Nothing to resume: the flat starts with no selections.
    }
  }

  @override
  Widget build(BuildContext context) {
    // The admin's Custom Views limits, loaded ahead of a tap.
    ref.listen(customViewsLimitsProvider, (_, _) {});
    final currentStep = ref.watch(customViewsActiveStepProvider);
    final access = ref.watch(customViewsAccessProvider);
    // The page button leads to the user's flats, so it needs at least one.
    final hasFlats =
        access == CustomViewsAccess.open || access == CustomViewsAccess.choose;
    // In the customer shell this screen stays mounted (tab 6 of an
    // IndexedStack), so initState runs once: reload each time the tab opens.
    ref.listen<int>(navigationProvider, (previous, next) {
      if (next == 6 && previous != 6) _reload();
    });
    // Admin Panel page copy and banner; empty until it loads or when unset,
    // and the built-in copy is used in its place.
    final pageAsync = ref.watch(customizationPageProvider);
    final page = pageAsync.valueOrNull ?? CustomizationPageContent.empty;
    // Admin Panel switches: hide everything behind a "not available" state when
    // Custom Views is off for this user's role.
    final closed = ref.watch(customViewsClosedProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // As the customer Custom Views tab, the main screen's menu opens
      // (full height, over the bottom bar).
      drawer: menuUnlessTab(context, const ConditionalDrawer()),
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      if (access == CustomViewsAccess.open &&
                          currentStep > kFirstCustomViewsStep) {
                        ref.read(customViewsStepProvider.notifier).state =
                            currentStep - 1;
                      } else if (Navigator.of(context).canPop()) {
                        // Opened as its own page (from MY PROPERTIES).
                        Navigator.of(context).pop();
                      } else if (!ShellBackScope.goBack(context)) {
                        // A tab: back to the page it was opened from.
                        final prevIndex = ref.read(previousNavigationProvider);
                        ref.read(navigationProvider.notifier).state = prevIndex;
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withOpacity(0.1),
                        ),
                      ),
                      child: Icon(
                        LucideIcons.arrowLeft,
                        size: 20,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          'M4 CUSTOM VIEWS',
                          style: GoogleFonts.gelasio(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SideMenuButton(),
                ],
              ),
            ),
            Expanded(
              // Switched off for this user (global / CP / investor): show the
              // "not available" state instead of the whole screen.
              child: closed
                  ? _buildUnavailable(context)
                  : RefreshIndicator(
                // Pull down to re-read the Admin Panel's Custom Views data.
                onRefresh: _reload,
                child: SingleChildScrollView(
                  // Pull-to-refresh works on short pages too.
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      // Intro (banner, title, subtitle, overview text, CTA) is
                      // hidden when customization_is_visible is OFF.
                      if (page.isVisible) ...[
                      // Banner Section
                      SizedBox(
                        height: 200,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // The Admin Panel banner (customization_hero_image).
                            // The bundled hero stands in when none is set or it
                            // fails to load; a plain tint covers the first load
                            // so the bundled one doesn't flash before it.
                            if (page.heroImage.isNotEmpty)
                              CachedNetworkImage(
                                // The backend's 1920 px copy
                                // (image_variants.dart).
                                imageUrl: sizedImageUrl(
                                  page.heroImage,
                                  ImageSize.large,
                                ),
                                fit: BoxFit.cover,
                                fadeInDuration: Duration.zero,
                                fadeOutDuration: Duration.zero,
                                placeholder: (context, url) => blurPlaceholder(
                                  page.heroImage,
                                  orElse: Container(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.05),
                                  ),
                                ),
                                errorWidget: (context, url, error) =>
                                    _bundledBanner(context),
                              )
                            else if (!pageAsync.hasValue)
                              Container(
                                color: Theme.of(context).colorScheme.onSurface
                                    .withValues(alpha: 0.05),
                              )
                            else
                              _bundledBanner(context),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Theme.of(context).scaffoldBackgroundColor
                                        .withValues(alpha: 0.4),
                                    Theme.of(context).scaffoldBackgroundColor,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Overview Section (full width: the text stays on the
                      // left when there is no button below it).
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'OVERVIEW',
                              style: GoogleFonts.gelasio(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 3,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              // Admin Panel page text (customization_description).
                              page.description.isNotEmpty
                                  ? page.description
                                  : 'Your home is a reflection of your soul. Experience total creative freedom in our Personalisation Suite. From master suites to bespoke kitchens, curate every detail of your future residence with real-time visualisation and elite material selections.',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                height: 1.7,
                                fontWeight: FontWeight.w500,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.75),
                              ),
                            ),
                            // Admin Panel CTA (customization_cta_text / _link).
                            // Only for users with an allotted flat.
                            if (hasFlats && page.ctaText.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              _ctaButton(context, page),
                            ],
                          ],
                        ),
                      ),
                      ],

                      SizedBox(key: _wizardKey, height: 24),

                      // Only an allotted flat can be customised. Without one
                      // the page is just its picture and text; the locked card
                      // stands in only when the admin has hidden those.
                      if (access == CustomViewsAccess.none && page.isVisible)
                        const SizedBox.shrink()
                      else if (access != CustomViewsAccess.open)
                        AllottedFlatGate(
                          access: access,
                          units:
                              ref.watch(allottedUnitsProvider).valueOrNull ??
                              const [],
                          onOpen: _openFlat,
                          onRetry: () => ref.invalidate(allottedUnitsProvider),
                        )
                      else ...[
                      // Journey Steps Track: Project/Unit -> Choose Materials
                      // -> Finalise (the Select Space step was removed; rooms
                      // are now tabs inside the materials step).
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _StepIconIndicator(
                              index: 0,
                              title: 'PROPERTY &\nUNIT',
                              icon: LucideIcons.building2,
                            ),
                            _StepIconIndicator(
                              index: 1,
                              title: 'CHOOSE\nMATERIALS',
                              icon: LucideIcons.layers,
                            ),
                            _StepIconIndicator(
                              index: 2,
                              title: 'FINALISE',
                              icon: LucideIcons.check,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Wizard Content Card
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF141B3A)
                              : Colors.white.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(40),
                          border: Border.all(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.08),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 24,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Consumer(
                          builder: (context, ref, child) {
                            // The flat is allotted, so Choose Materials is the
                            // first step and there is no BACK to the property.
                            final activeStep = ref.watch(
                              customViewsActiveStepProvider,
                            );
                            final isFirstStep =
                                activeStep == kFirstCustomViewsStep;
                            // With several flats, BACK returns to the list.
                            // Not for investors: they open a flat from My
                            // Custom Views, and the ← arrow at the top takes
                            // them back to that list.
                            final cvAuth = ref.watch(authProvider);
                            final isInvestor =
                                (cvAuth.user?['role'] ?? cvAuth.role ?? '')
                                    .toString()
                                    .toLowerCase() ==
                                'investor';
                            final canChangeFlat =
                                !isInvestor &&
                                (ref
                                            .watch(allottedUnitsProvider)
                                            .valueOrNull
                                            ?.length ??
                                        0) >
                                    1;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildStepWizardBody(activeStep),

                                const SizedBox(height: 32),

                                // Separator line before footer
                                Container(
                                  height: 1,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface.withValues(alpha: 0.08),
                                ),
                                const SizedBox(height: 20),

                                // Navigation Footer — web parity: NEXT centered on
                                // top, BACK centered below (mobile flex-col-reverse).
                                SizedBox(
                                  width: double.infinity,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    verticalDirection: VerticalDirection.up,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Hidden on the first step, unless there
                                      // is another flat to go back and choose.
                                      if (!isFirstStep || canChangeFlat) ...[
                                        GestureDetector(
                                          onTap: () => isFirstStep
                                              ? closeAllottedUnit(ref)
                                              : ref
                                                        .read(
                                                          customViewsStepProvider
                                                              .notifier,
                                                        )
                                                        .state =
                                                    activeStep - 1,
                                          child: Text(
                                            isFirstStep
                                                ? 'CHANGE FLAT'
                                                : 'BACK',
                                            style: GoogleFonts.gelasio(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.75),
                                              letterSpacing: 2,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                      ],
                                      GestureDetector(
                                        onTap: () {
                                          if (activeStep < 2) {
                                            ref
                                                    .read(
                                                      customViewsStepProvider
                                                          .notifier,
                                                    )
                                                    .state =
                                                activeStep + 1;
                                            return;
                                          }
                                          _confirmSelections();
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 32,
                                            vertical: 14,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.onSurface,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Text(
                                            activeStep < 2
                                                ? 'NEXT STEP'
                                                : (_saving
                                                      ? 'SAVING…'
                                                      : 'CONFIRM SELECTIONS'),
                                            style: GoogleFonts.gelasio(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w700,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.surface,
                                              letterSpacing: 1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      ],

                      // Website parity: with no flat allotted yet, the admin's
                      // Showcase pictures follow: under the "Opens at
                      // allotment" card, or under the text when the card is
                      // not shown (32 below either).
                      if (access == CustomViewsAccess.none)
                        CustomViewsShowcaseSection(
                          padding: page.isVisible
                              ? const EdgeInsets.symmetric(horizontal: 24)
                              : const EdgeInsets.fromLTRB(16, 32, 16, 0),
                        ),

                      const SizedBox(height: 64),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shown when the Admin Panel has switched Custom Views off for this user
  /// (globally, or for CP / investor accounts) — or when the server replies
  /// 403 CUSTOM_VIEWS_CLOSED.
  Widget _buildUnavailable(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.lock, size: 40, color: onSurface.withValues(alpha: 0.4)),
            const SizedBox(height: 20),
            Text(
              "Custom Views isn't available right now",
              textAlign: TextAlign.center,
              style: GoogleFonts.gelasio(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: onSurface,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Please check back later.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The intro's main button (customization_cta_text).
  Widget _ctaButton(BuildContext context, CustomizationPageContent page) {
    return GestureDetector(
      onTap: () => _onCta(context, page),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.onSurface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          page.ctaText.toUpperCase(),
          style: GoogleFonts.gelasio(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: Theme.of(context).colorScheme.surface,
          ),
        ),
      ),
    );
  }

  Future<void> _onCta(
    BuildContext context,
    CustomizationPageContent page,
  ) async {
    final link = page.ctaLink.trim();
    // Any real external link just opens.
    if (link.startsWith('http')) {
      final uri = Uri.tryParse(link);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }
    // "/custom-views" (or empty) stays on this screen and goes to the wizard,
    // or to the list of flats. The button is hidden without an allotted flat.
    if (ref.read(customViewsAccessProvider) == CustomViewsAccess.open) {
      ref.read(customViewsStepProvider.notifier).state = kFirstCustomViewsStep;
    }
    final wizard = _wizardKey.currentContext;
    if (wizard != null) {
      await Scrollable.ensureVisible(
        wizard,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _buildStepWizardBody(int step) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: () {
        switch (step) {
          case 1:
            return const _MaterialsSelectionStep(key: ValueKey(1));
          case 2:
            return const _FinaliseStep(key: ValueKey(2));
          default:
            return const SizedBox();
        }
      }(),
    );
  }
}

class _StepIconIndicator extends ConsumerWidget {
  final int index;
  final String title;
  final IconData icon;

  const _StepIconIndicator({
    required this.index,
    required this.title,
    required this.icon,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeStep = ref.watch(customViewsActiveStepProvider);

    // Web logic: when the flat is allotted (bookingId OR allocationId), Step 0
    // is ALLOTTED and locked.
    final bool isAllotted =
        ref.watch(customViewsIsAllottedProvider) && index == 0;
    final bool isFilled = activeStep >= index;
    final bool isActive = activeStep == index;

    final foreground = Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;

    return GestureDetector(
      onTap: isAllotted
          ? null
          : () => ref.read(customViewsStepProvider.notifier).state = index,
      child: Opacity(
        opacity: isAllotted && !isActive ? 0.5 : 1.0,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isFilled ? foreground : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isFilled ? foreground : foreground.withOpacity(0.12),
                ),
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: foreground.withOpacity(0.12),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                isAllotted ? LucideIcons.check : icon,
                size: 24,
                color: isFilled ? surface : foreground,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isAllotted ? 'ALLOTTED' : title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: isFilled ? foreground : foreground.withOpacity(0.68),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Web parity: unique space names from the fetched config (categories[].spaces[].name).
/// Shown on the Space / Materials steps while the chosen project's own
/// rooms and finishes load.
class _ConfigLoading extends StatelessWidget {
  const _ConfigLoading();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80),
      child: Center(
        child: CircularProgressIndicator.adaptive(
          valueColor: AlwaysStoppedAnimation<Color>(
            Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

List<String> configSpaceNames(Map<String, dynamic>? config) {
  if (config == null) return [];
  final set = <String>{};
  for (final c in ((config['categories'] as List?) ?? [])) {
    for (final s in (((c as Map)['spaces'] as List?) ?? [])) {
      final n = s is Map ? s['name'] : null;
      if (n != null) set.add(n.toString());
    }
  }
  return set.toList();
}

/// Default rooms shown as tabs in the materials step when the project has no
/// room setup of its own (configSpaceNames is empty).
const List<String> kDefaultCustomViewRooms = [
  'Master Bedroom',
  'Living Hall',
  'Kitchen Space',
  'Guest Suite',
];

/// The rooms to show as tabs (and to join into the `space` field on save):
/// the project's own rooms, or the four defaults when it has none.
List<String> customViewRooms(Map<String, dynamic>? config) {
  final configRooms = configSpaceNames(config);
  return configRooms.isNotEmpty ? configRooms : kDefaultCustomViewRooms;
}

// ======================== Step 1 ========================
class _MaterialsSelectionStep extends ConsumerWidget {
  const _MaterialsSelectionStep({super.key});

  Color _hexToColor(String hexString) {
    final buffer = StringBuffer();
    if (hexString.length == 6 || hexString.length == 7) buffer.write('ff');
    buffer.write(hexString.replaceFirst('#', ''));
    return Color(int.parse(buffer.toString(), radix: 16));
  }

  // Web parity: category icon by title (tile->layers, paint->bucket, door->box).
  IconData _categoryIcon(String? title) {
    final t = (title ?? '').toLowerCase();
    if (t.contains('tile')) return LucideIcons.layers;
    if (t.contains('paint')) return LucideIcons.paintBucket;
    if (t.contains('door')) return LucideIcons.box;
    return LucideIcons.palette;
  }

  // Normalized categories {_id, title, options} for a space (config or generic).
  List<Map<String, dynamic>> _catsForSpace(
    Map<String, dynamic>? config,
    List genericCats,
    String space,
  ) {
    if (config != null && (config['categories'] as List?)?.isNotEmpty == true) {
      final result = <Map<String, dynamic>>[];
      for (final c in ((config['categories'] as List?) ?? [])) {
        final catObj = (c as Map)['category'];
        final catId =
            (catObj is Map ? catObj['_id'] : catObj)?.toString() ?? '';
        final catTitle = catObj is Map
            ? (catObj['title'] ?? 'Category')
            : 'Category';
        List options = [];
        for (final s in ((c['spaces'] as List?) ?? [])) {
          if (s is Map && s['name'] == space) {
            options = (s['options'] as List?) ?? [];
            break;
          }
        }
        if (options.isNotEmpty) {
          result.add({'_id': catId, 'title': catTitle, 'options': options});
        }
      }
      if (result.isNotEmpty) return result;
      // No config match for this room → fall back to generic categories.
    }
    return genericCats
        .map<Map<String, dynamic>>(
          (cat) => {
            '_id': cat['_id']?.toString() ?? '',
            'title': cat['title'] ?? 'Category',
            'options': (cat['options'] as List?) ?? [],
          },
        )
        .where((c) => (c['options'] as List).isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final optionsAsync = ref.watch(customizationOptionsProvider);
    final selections = ref.watch(customViewsSelectionsProvider);
    final scheme = Theme.of(context).colorScheme;
    final config = ref.watch(currentCustomViewsConfigProvider);
    if (ref.watch(customViewsConfigLoadingProvider)) {
      return const _ConfigLoading();
    }
    final genericCats = optionsAsync.asData?.value ?? [];

    // Room tabs = every room of the project's setup (or the four defaults when
    // it has none). The Select Space step is gone, so the rooms are no longer a
    // user selection — they come straight from the config.
    final isConfigMode = configSpaceNames(config).isNotEmpty;
    final spacesList = customViewRooms(config);
    final activeProvider = ref.watch(customViewsActiveSpaceProvider);
    final activeSpace =
        (activeProvider != null && spacesList.contains(activeProvider))
        ? activeProvider
        : (spacesList.isNotEmpty ? spacesList.first : 'Full Unit');

    final spaceSel = selections[activeSpace] is Map
        ? Map<String, dynamic>.from(selections[activeSpace])
        : <String, dynamic>{};
    final activeCats = _catsForSpace(config, genericCats, activeSpace);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'CHOOSE\nMATERIALS',
          style: GoogleFonts.gelasio(
            fontSize: 28,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Select from our curated collection',
          style: GoogleFonts.inter(
            fontSize: 12,
            color: scheme.onSurface.withOpacity(0.54),
          ),
        ),
        const SizedBox(height: 32),
        if (!isConfigMode && optionsAsync.isLoading)
          const Center(child: CircularProgressIndicator.adaptive())
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Web parity: horizontal room tab bar with completion count.
              if (spacesList.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 32),
                  padding: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.onSurface.withOpacity(0.12),
                      ),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: spacesList.map((room) {
                        final isActive = activeSpace == room;
                        final roomSel = selections[room] is Map
                            ? Map<String, dynamic>.from(selections[room])
                            : <String, dynamic>{};
                        final selected = roomSel.length;
                        final total = _catsForSpace(
                          config,
                          genericCats,
                          room,
                        ).length;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () =>
                                ref
                                        .read(
                                          customViewsActiveSpaceProvider
                                              .notifier,
                                        )
                                        .state =
                                    room,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? scheme.onSurface
                                    : scheme.onSurface.withOpacity(0.04),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? scheme.onSurface
                                      : scheme.onSurface.withOpacity(0.1),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    room.toUpperCase(),
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 1.2,
                                      color: isActive
                                          ? scheme.surface
                                          : scheme.onSurface.withOpacity(0.6),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? scheme.surface.withOpacity(0.2)
                                          : scheme.onSurface.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '$selected/$total',
                                      style: GoogleFonts.inter(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                        color: isActive
                                            ? scheme.surface
                                            : scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),

              // Web parity: empty state when this space has no options.
              if (activeCats.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No materials available for this space.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: scheme.onSurface.withOpacity(0.68),
                      ),
                    ),
                  ),
                ),
              // Categories with option cards (per active space).
              ...activeCats.map<Widget>((cat) {
                final catId = cat['_id'];
                final options = (cat['options'] as List?) ?? [];
                if (options.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Web parity: icon circle + title + "Select materials for X".
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: scheme.onSurface.withOpacity(0.06),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: scheme.onSurface.withOpacity(0.12),
                              ),
                            ),
                            child: Icon(
                              _categoryIcon(cat['title']),
                              size: 18,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (cat['title']?.toUpperCase() ?? 'CATEGORY'),
                                  style: GoogleFonts.gelasio(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 2,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'SELECT MATERIALS FOR ${activeSpace.toUpperCase()}',
                                  style: GoogleFonts.inter(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.2,
                                    color: scheme.onSurface.withOpacity(0.68),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              childAspectRatio: 0.78,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final opt = options[index];
                          final isSelected = isSameSelectionOption(
                            spaceSel[catId],
                            opt,
                          );

                          return GestureDetector(
                            onTap: () {
                              final newSelections = Map<String, dynamic>.from(
                                selections,
                              );
                              final roomMap = Map<String, dynamic>.from(
                                newSelections[activeSpace] is Map
                                    ? newSelections[activeSpace]
                                    : {},
                              );
                              roomMap[catId] = opt;
                              newSelections[activeSpace] = roomMap;
                              ref
                                      .read(
                                        customViewsSelectionsProvider.notifier,
                                      )
                                      .state =
                                  newSelections;
                            },
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? scheme.onSurface.withOpacity(0.04)
                                    : scheme.onSurface.withOpacity(0.02),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isSelected
                                      ? scheme.onSurface
                                      : scheme.onSurface.withOpacity(0.1),
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Web parity: 4:3 swatch (color/image).
                                  AspectRatio(
                                    aspectRatio: 4 / 3,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: opt['colorCode'] != null
                                              ? Container(
                                                  color: _hexToColor(
                                                    opt['colorCode'],
                                                  ),
                                                )
                                              // An empty image gets the
                                              // placeholder below; an
                                              // /uploads path is resolved
                                              // against the API host.
                                              : (opt['image'] ?? '')
                                                    .toString()
                                                    .trim()
                                                    .isNotEmpty
                                              ? Image.network(
                                                  // The backend's card-size
                                                  // copy (image_variants.dart).
                                                  sizedImageUrl(
                                                    ref
                                                        .read(apiClientProvider)
                                                        .resolveUrl(
                                                          opt['image']
                                                              .toString()
                                                              .trim(),
                                                        ),
                                                    ImageSize.card,
                                                  ),
                                                  fit: BoxFit.cover,
                                                  errorBuilder:
                                                      (
                                                        context,
                                                        error,
                                                        stackTrace,
                                                      ) => Container(
                                                        color: scheme.onSurface
                                                            .withOpacity(0.05),
                                                        child: Icon(
                                                          LucideIcons.image,
                                                          color: scheme
                                                              .onSurface
                                                              .withOpacity(0.2),
                                                        ),
                                                      ),
                                                )
                                              : Container(
                                                  color: scheme.onSurface
                                                      .withOpacity(0.05),
                                                  child: Icon(
                                                    LucideIcons.box,
                                                    color: scheme.onSurface
                                                        .withOpacity(0.2),
                                                  ),
                                                ),
                                        ),
                                        if (isSelected)
                                          Positioned(
                                            top: 8,
                                            right: 8,
                                            child: Container(
                                              width: 22,
                                              height: 22,
                                              decoration: BoxDecoration(
                                                color: scheme.onSurface,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: scheme.surface,
                                                ),
                                              ),
                                              child: Icon(
                                                LucideIcons.check,
                                                size: 12,
                                                color: scheme.surface,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    opt['name']?.toUpperCase() ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.3,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  // Web parity: materialCode / materialType footer.
                                  Container(
                                    padding: const EdgeInsets.only(top: 6),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        top: BorderSide(
                                          color: scheme.onSurface.withOpacity(
                                            0.08,
                                          ),
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          opt['materialCode'] ?? 'M4-STD',
                                          style: GoogleFonts.inter(
                                            fontSize: 8,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1,
                                            color: scheme.onSurface.withOpacity(
                                              0.68,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          opt['materialType'] ?? 'MATTE',
                                          style: GoogleFonts.inter(
                                            fontSize: 8,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1,
                                            color: scheme.onSurface.withOpacity(
                                              0.68,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              }),
              // Web parity: "Ready to Proceed?" + Finalise Selections shortcut.
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      'READY TO PROCEED?',
                      style: GoogleFonts.gelasio(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3,
                        color: scheme.onSurface.withOpacity(0.68),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Review your choices in the final step',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: scheme.onSurface.withOpacity(0.68),
                      ),
                    ),
                    const SizedBox(height: 20),
                    GestureDetector(
                      onTap: () =>
                          ref.read(customViewsStepProvider.notifier).state = 2,
                      child: Container(
                        width: double.infinity,
                        height: 54,
                        decoration: BoxDecoration(
                          color: scheme.onSurface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'FINALISE SELECTIONS',
                              style: GoogleFonts.gelasio(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2,
                                color: scheme.surface,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              LucideIcons.arrowRight,
                              size: 16,
                              color: scheme.surface,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    ).animate().fadeIn();
  }
}

// ======================== Step 2 ========================
class _FinaliseStep extends ConsumerWidget {
  const _FinaliseStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selections = ref.watch(customViewsSelectionsProvider);
    final projectsAsync = ref.watch(projectsProvider);
    final selectedProject = ref.watch(customViewsProjectProvider);
    final selectedUnit = ref.watch(customViewsUnitProvider);
    final optionsAsync = ref.watch(customizationOptionsProvider);
    final unitNumber = ref.watch(customViewsUnitNumberProvider);
    final block = ref.watch(customViewsBlockProvider);
    final wing = ref.watch(customViewsWingProvider);
    final config = ref.watch(currentCustomViewsConfigProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'FINALISE',
          style: GoogleFonts.gelasio(
            fontSize: 28,
            fontWeight: FontWeight.w500,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Confirm your selections',
          style: GoogleFonts.inter(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.75),
          ),
        ),
        const SizedBox(height: 40),

        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.02),
            border: Border.all(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.1),
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                // Whiter header background so the labels read clearly.
                color: Theme.of(context).colorScheme.surface,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'ITEM',
                      style: GoogleFonts.gelasio(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.9),
                      ),
                    ),
                    Text(
                      'SELECTION',
                      style: GoogleFonts.gelasio(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.9),
                      ),
                    ),
                  ],
                ),
              ),
              // Web parity: Project / Unit Number / Configuration / Block / Wing.
              _SummaryRow(
                label: 'Property',
                value: projectsAsync.maybeWhen(
                  data: (p) => p.firstWhere(
                    (e) => e['_id'] == selectedProject,
                    orElse: () => {'title': 'Standard'},
                  )['title'],
                  orElse: () => 'Standard',
                ),
              ),
              _SummaryRow(
                label: 'Unit Number',
                value: (unitNumber == null || unitNumber.isEmpty)
                    ? 'N/A'
                    : unitNumber,
              ),
              _SummaryRow(label: 'Configuration', value: selectedUnit),
              _SummaryRow(
                label: 'Block / Tower',
                value: (block == null || block.isEmpty) ? 'N/A' : block,
              ),
              _SummaryRow(
                label: 'Wing',
                value: (wing == null || wing.isEmpty) ? 'N/A' : wing,
              ),
              // Web parity: iterate ALL selection entries — per-space maps
              // ({space: {catId: opt}}) and flat ({catId: opt}) selections.
              ...(() {
                String catTitleFor(dynamic catId) {
                  String title = catId.toString();
                  optionsAsync.maybeWhen(
                    data: (cats) {
                      final cat = cats.firstWhere(
                        (c) => c['_id'] == catId,
                        orElse: () => null,
                      );
                      if (cat != null) title = cat['title'];
                    },
                    orElse: () {},
                  );
                  return title;
                }

                final rows = <Widget>[];
                selections.forEach((key, val) {
                  if (key == 'space' || key == 'spaces' || key == 'status') {
                    return;
                  }
                  if (val is Map && val['_id'] == null && val['name'] == null) {
                    // Per-space map: {catId: opt}.
                    val.forEach((catId, opt) {
                      if (opt is Map && opt['name'] != null) {
                        rows.add(
                          _SummaryRow(
                            label: '$key / ${catTitleFor(catId)}'.toUpperCase(),
                            value: withMaterialCode(
                              opt['name'].toString(),
                              opt,
                            ),
                          ),
                        );
                      }
                    });
                  } else if (val is Map && val['name'] != null) {
                    // Flat: catId -> opt.
                    rows.add(
                      _SummaryRow(
                        label: catTitleFor(key).toUpperCase(),
                        value: withMaterialCode(val['name'].toString(), val),
                      ),
                    );
                  }
                });
                return rows;
              })(),
            ],
          ),
        ),
      ],
    ).animate().fadeIn();
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final String? subValue;

  const _SummaryRow({required this.label, required this.value, this.subValue});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.09),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface.withOpacity(0.9),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // A long material name wraps instead of overflowing the row.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.4,
            ),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value.toUpperCase(),
                textAlign: TextAlign.end,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                  letterSpacing: 0,
                ),
              ),
              if (subValue != null)
                Text(
                  subValue!,
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.tertiary,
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

// ======================== Additional Sections ========================

class _PremiumMaterialsSection extends StatelessWidget {
  const _PremiumMaterialsSection();

  @override
  Widget build(BuildContext context) {
    final List<Map<String, String>> materials = [
      {
        "title": "& Marble Variants",
        "img":
            "https://images.unsplash.com/photo-1600585154340-be6161a56a0c?auto=format&fit=crop&q=80",
        "count": "12+ VARIANTS",
      },
      {
        "title": "Best Wood Textures",
        "img":
            "https://images.unsplash.com/photo-1541888946425-d81bb19240f5?auto=format&fit=crop&q=80",
        "count": "8+ TEXTURES",
      },
      {
        "title": "Elite Finishes",
        "img":
            "https://images.unsplash.com/photo-1600607687939-ce8a6c25118c?auto=format&fit=crop&q=80",
        "count": "20+ OPTIONS",
      },
    ];

    return Column(
      children: [
        Text(
          'THE COLLECTION',
          style: GoogleFonts.gelasio(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 4,
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.54),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'PREMIUM\nMATERIALS',
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 32,
            fontWeight: FontWeight.w500,
            color: Theme.of(context).colorScheme.onSurface,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 48),
        SizedBox(
          height: 180,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: materials.length,
            separatorBuilder: (context, index) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              final mat = materials[index];
              return SizedBox(
                width: 120, // Arch shape mimicking web
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(60),
                        bottom: Radius.circular(60),
                      ),
                      child: Image.network(
                        mat['img']!,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Container(
                          color: Colors.black.withOpacity(0.05),
                          child: const Center(
                            child: Icon(
                              LucideIcons.image,
                              color: Color(0x1F0C312B),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(60),
                          bottom: Radius.circular(60),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.8),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            mat['title']!,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.background,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            mat['count']!,
                            style: GoogleFonts.gelasio(
                              fontSize: 7,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(
                                context,
                              ).colorScheme.background.withOpacity(0.54),
                              letterSpacing: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
