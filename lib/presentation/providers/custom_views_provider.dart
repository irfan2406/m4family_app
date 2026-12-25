import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

// Provider for fetching Customization Options — ALWAYS for the wizard's own
// project (GET /api/catalog/customization-options?projectId=<id>). Without a
// project the server returns every project's categories and materials mixed
// together (a Clédor flat was offered SKAI's choices), so with no project
// selected yet there is simply nothing to offer.
final customizationOptionsProvider = FutureProvider<List<dynamic>>((ref) async {
  final projectId = ref.watch(customViewsProjectProvider);
  if (projectId == null || projectId.trim().isEmpty) return const [];
  final apiClient = ref.watch(apiClientProvider);
  final response = await apiClient.getCustomizationOptions(
    projectId: projectId,
  );
  if (response.statusCode == 200 || response.statusCode == 201) {
    return response.data['data'] ?? [];
  } else {
    throw Exception('Failed to load customization options');
  }
});

/// Admin Panel > Custom Views page copy, read from `GET /api/config`:
/// `customization_hero_title`, `customization_description` and
/// `customization_hero_image` (an `/uploads/...` path, resolved against the
/// API host, which redirects to the media bucket the website uses), and
/// `customization_my_views_image`, the picture at the top of My Custom Views
/// (customer and investor; same kind of path).
///
/// Empty fields mean "nothing set": the screens then keep their built-in copy
/// and banner rather than showing a blank.
/// The admin's Custom Views limits, as the website reads them from
/// GET /api/config: `customization_revision_limit` (how many times sent
/// selections may be sent, when a flat carries no `submissionsAllowed` of its
/// own) and `customization_window_days` (for how many days after allotment).
/// A missing or invalid value falls back to the website's 2 and 30.
class CustomViewsLimits {
  const CustomViewsLimits({
    this.maxSubmissions = defaultMaxSubmissions,
    this.windowDays = defaultWindowDays,
  });

  static const int defaultMaxSubmissions = 2;
  static const int defaultWindowDays = 30;

  final int maxSubmissions;
  final int windowDays;

  static int _positive(dynamic value, int fallback) {
    final n = num.tryParse('${value ?? ''}');
    return n != null && n.isFinite && n > 0 ? n.toInt() : fallback;
  }

  /// Reads the /api/config body (`{status, data: {...}}`) or its data.
  factory CustomViewsLimits.fromConfig(dynamic body) {
    final data = body is Map && body['data'] is Map ? body['data'] : body;
    if (data is! Map) return const CustomViewsLimits();
    return CustomViewsLimits(
      maxSubmissions: _positive(
        data['customization_revision_limit'],
        defaultMaxSubmissions,
      ),
      windowDays: _positive(
        data['customization_window_days'],
        defaultWindowDays,
      ),
    );
  }
}

class CustomizationPageContent {
  final String title;
  final String subtitle;
  final String description;
  final String heroImage;

  /// The picture at the top of My Custom Views (`customization_my_views_image`);
  /// empty = the app's own picture (assets/custom_view_1.png).
  final String myViewsImage;
  final String ctaText;
  final String ctaLink;

  /// On/off switches from the Admin Panel. The server's rule is "missing = ON,
  /// `false` or `"false"` = OFF", so each defaults to true.
  final bool isEnabledGlobal;
  final bool allowCpAccess;
  final bool allowInvestorAccess;
  final bool isVisible;

  /// Revision limit and days window (see [CustomViewsLimits]).
  final CustomViewsLimits limits;

  const CustomizationPageContent({
    this.title = '',
    this.subtitle = '',
    this.description = '',
    this.heroImage = '',
    this.myViewsImage = '',
    this.ctaText = '',
    this.ctaLink = '',
    this.isEnabledGlobal = true,
    this.allowCpAccess = true,
    this.allowInvestorAccess = true,
    this.isVisible = true,
    this.limits = const CustomViewsLimits(),
  });

  static const empty = CustomizationPageContent();

  /// Whether Custom Views is switched OFF for a user with this (lowercase)
  /// [role]: globally off, or off for that partner/investor account.
  bool closedForRole(String role) {
    if (!isEnabledGlobal) return true;
    if (role == 'cp' && !allowCpAccess) return true;
    if (role == 'investor' && !allowInvestorAccess) return true;
    return false;
  }
}

CustomizationPageContent parseCustomizationPage(
  dynamic payload,
  String Function(String?) resolveUrl,
) {
  final data = payload is Map ? payload['data'] : null;
  if (data is! Map) return CustomizationPageContent.empty;
  String text(String key) => (data[key] ?? '').toString().trim();
  // Server rule: a missing key is ON; a literal false / "false" is OFF.
  bool sw(String key) {
    if (!data.containsKey(key)) return true;
    final v = data[key];
    if (v == false) return false;
    if (v is String && v.trim().toLowerCase() == 'false') return false;
    return true;
  }

  final image = text('customization_hero_image');
  final myViewsImage = text('customization_my_views_image');
  return CustomizationPageContent(
    title: text('customization_hero_title'),
    subtitle: text('customization_hero_subtitle'),
    description: text('customization_description'),
    heroImage: image.isEmpty ? '' : resolveUrl(image),
    myViewsImage: myViewsImage.isEmpty ? '' : resolveUrl(myViewsImage),
    ctaText: text('customization_cta_text'),
    ctaLink: text('customization_cta_link'),
    isEnabledGlobal: sw('customization_is_enabled_global'),
    allowCpAccess: sw('customization_allow_cp_access'),
    allowInvestorAccess: sw('customization_allow_investor_access'),
    isVisible: sw('customization_is_visible'),
    limits: CustomViewsLimits.fromConfig(data),
  );
}

/// True when Custom Views is switched off for the signed-in user's role.
///
/// Drives hiding the Custom Views menu item and showing the "not available"
/// state. Defaults to OPEN while the config is still loading or if it fails,
/// so a network blip never locks anyone out — the server's 403 is the backstop.
final customViewsClosedProvider = Provider<bool>((ref) {
  final page =
      ref.watch(customizationPageProvider).valueOrNull ??
      CustomizationPageContent.empty;
  final role = (ref.watch(authProvider).user?['role'] ?? '')
      .toString()
      .toLowerCase();
  return page.closedForRole(role);
});

final customizationPageProvider = FutureProvider<CustomizationPageContent>((
  ref,
) async {
  final apiClient = ref.watch(apiClientProvider);
  try {
    final response = await apiClient.getPublicConfig();
    return parseCustomizationPage(response.data, apiClient.resolveUrl);
  } catch (_) {
    return CustomizationPageContent.empty;
  }
});

/// Re-reads everything the Custom Views screens show from the server: the page
/// copy, the categories with their finish options, and the project/unit setup.
///
/// The backend asks for a fresh load on every open (most options carry no
/// `updatedAt`, so there is nothing reliable to cache against). Without this
/// the providers kept the first copy for the whole session, so Admin Panel
/// edits never reached an open app. The returned future completes once the
/// new data is in, for pull-to-refresh.
Future<void> reloadCustomViewsData(WidgetRef ref) async {
  ref.invalidate(customizationPageProvider);
  ref.invalidate(customizationOptionsProvider);
  ref.invalidate(customViewsConfigProvider);
  try {
    await Future.wait([
      ref.read(customizationPageProvider.future),
      ref.read(customizationOptionsProvider.future),
      ref.read(customViewsConfigProvider.future),
    ]);
  } catch (_) {
    // A failed reload leaves each screen on its own error/fallback state.
  }
}

// Wizard steps: 0 = the allotted flat (fixed, never picked by the user),
// 1 = Choose Materials, 2 = Finalise.
final customViewsStepProvider = StateProvider<int>((ref) => 0);

/// The first step the user can work on. Step 0 only marks the flat as allotted.
const kFirstCustomViewsStep = 1;

/// The step on screen: never the locked allotment step.
final customViewsActiveStepProvider = Provider<int>((ref) {
  final step = ref.watch(customViewsStepProvider);
  return step < kFirstCustomViewsStep ? kFirstCustomViewsStep : step;
});

// Web parity: fetch the project/unit-specific config (spaces + per-space options).
// Returns null when no specific config exists (frontend falls back to defaults).
final customViewsConfigProvider = FutureProvider<Map<String, dynamic>?>((
  ref,
) async {
  final projectId = ref.watch(customViewsProjectProvider);
  final unit = ref.watch(customViewsUnitProvider);
  if (projectId == null || projectId.isEmpty) return null;
  final apiClient = ref.watch(apiClientProvider);
  try {
    final response = await apiClient.getCustomViewsConfig(projectId, unit);
    final data = response.data;
    if (response.statusCode == 200 &&
        data['status'] == true &&
        data['data'] != null &&
        data['data']['categories'] != null) {
      return {
        ...Map<String, dynamic>.from(data['data']),
        // Which project + flat type this config belongs to, so a screen
        // never shows it for another one while the new config loads.
        kConfigForProject: projectId,
        kConfigForUnit: unit,
      };
    }
  } catch (_) {
    // Fall back to defaults on any error.
  }
  return null;
});

/// Keys [customViewsConfigProvider] adds to the config it returns.
const kConfigForProject = '_forProject';
const kConfigForUnit = '_forUnit';

/// The project/unit config for the CURRENT project and flat type only.
///
/// While a new project's config loads, [customViewsConfigProvider]'s
/// valueOrNull still holds the PREVIOUS project's config — that is how a
/// Clédor flat briefly showed SKAI's rooms. This returns null instead.
final currentCustomViewsConfigProvider = Provider<Map<String, dynamic>?>((
  ref,
) {
  final config = ref.watch(customViewsConfigProvider).valueOrNull;
  if (config == null) return null;
  if (config[kConfigForProject] != ref.watch(customViewsProjectProvider) ||
      config[kConfigForUnit] != ref.watch(customViewsUnitProvider)) {
    return null;
  }
  return config;
});

/// True while the config for the current project/flat type is still loading,
/// so screens show a spinner rather than the built-in fallback rooms.
final customViewsConfigLoadingProvider = Provider<bool>((ref) {
  final project = ref.watch(customViewsProjectProvider);
  if (project == null || project.isEmpty) return false;
  return ref.watch(customViewsConfigProvider).isLoading &&
      ref.watch(currentCustomViewsConfigProvider) == null;
});

/// A project id from a record's `project` field, which the API sends either
/// populated ({_id, title, …}) or as the bare id string.
String? customViewsProjectIdOf(dynamic project) => customViewsRecordId(project);

/// The id of any linked record (project, booking, allocation), which the API
/// sends either populated or as the bare id string.
String? customViewsRecordId(dynamic record) {
  final id = (record is Map ? record['_id'] : record)?.toString().trim();
  return (id == null || id.isEmpty) ? null : id;
}

/// Points the wizard at [projectId]. When that is a DIFFERENT project, the
/// previous project's rooms, finishes, active room, block, wing and unit
/// number are cleared — they belong to the old project and must never carry
/// into another project's flat. Callers set the new project's values after.
void selectCustomViewsProject(WidgetRef ref, String? projectId) {
  final id = (projectId == null || projectId.trim().isEmpty)
      ? null
      : projectId.trim();
  if (ref.read(customViewsProjectProvider) == id) return;
  ref.read(customViewsProjectProvider.notifier).state = id;
  ref.read(customViewsSelectionsProvider.notifier).state = {};
  ref.read(customViewsActiveSpaceProvider.notifier).state = null;
  ref.read(customViewsBlockProvider.notifier).state = null;
  ref.read(customViewsWingProvider.notifier).state = null;
  ref.read(customViewsUnitNumberProvider.notifier).state = null;
}

// State for Selected Project ID
final customViewsProjectProvider = StateProvider<String?>((ref) => null);

// State for Selected Unit Configuration
final customViewsUnitProvider = StateProvider<String>((ref) => '3 BHK');

// State for Selections (Key = Category ID or 'space', Value = Selected Option object)
final customViewsSelectionsProvider = StateProvider<Map<String, dynamic>>(
  (ref) => {},
);

// State for Booking ID (if alloted)
final customViewsBookingIdProvider = StateProvider<String?>((ref) => null);

// State for Allocation ID — sent INSTEAD of bookingId for a my-units row whose
// `type` is "Allocation" (an admin allotment). "Booking" and "Investor" rows
// keep using bookingId. (Backend spec, 3 Dec 2026.)
final customViewsAllocationIdProvider = StateProvider<String?>((ref) => null);

/// True when the wizard is pinned to an admin-allotted flat — either a
/// booking/investor allotment (bookingId) or an allocation (allocationId).
/// The wizard then locks the Project/Unit step and opens on CHOOSE MATERIALS.
final customViewsIsAllottedProvider = Provider<bool>(
  (ref) =>
      ref.watch(customViewsBookingIdProvider) != null ||
      ref.watch(customViewsAllocationIdProvider) != null,
);

// State for Unit Number
final customViewsUnitNumberProvider = StateProvider<String?>((ref) => null);

// State for Block / Tower (web parity)
final customViewsBlockProvider = StateProvider<String?>((ref) => null);

// State for Wing (web parity)
final customViewsWingProvider = StateProvider<String?>((ref) => null);

// State for the active space tab in the materials step (web parity)
final customViewsActiveSpaceProvider = StateProvider<String?>((ref) => null);

// State for Edit Mode
final customViewsEditModeProvider = StateProvider<bool>((ref) => false);
