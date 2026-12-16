import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';

/// The flats the admin has allotted to the signed-in user
/// (GET /api/customization/my-units — allotted flats only, 3 Dec 2026 spec).
///
/// Throws when the list cannot be read, so a network problem is never shown as
/// "no unit is allotted to you". Read again when a different user signs in.
final allottedUnitsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  ref.watch(
    authProvider.select((s) => (s.user?['_id'] ?? s.user?['id'])?.toString()),
  );
  final response = await ref.watch(apiClientProvider).getMyUnits();
  final body = response.data;
  if (body is! Map || body['status'] != true) {
    throw Exception('Could not load your units');
  }
  final rows = body['data'];
  return [
    if (rows is List)
      for (final row in rows)
        if (row is Map) Map<String, dynamic>.from(row),
  ];
});

/// What the Custom Views wizard may show.
enum CustomViewsAccess {
  /// The allotted flats are still loading.
  loading,

  /// They could not be loaded: offer a retry.
  failed,

  /// Nothing is allotted: the wizard stays closed.
  none,

  /// Flats are allotted, but none of them is open in the wizard yet.
  choose,

  /// One of the user's own allotted flats is open.
  open,
}

/// The website's rule: the wizard opens only for a flat found in the user's
/// own allotted list. An id on its own is not enough — it can be left over
/// from a cancelled flat or from the previous user of this phone.
final customViewsAccessProvider = Provider<CustomViewsAccess>((ref) {
  final openId =
      ref.watch(customViewsAllocationIdProvider) ??
      ref.watch(customViewsBookingIdProvider);
  return ref
      .watch(allottedUnitsProvider)
      .when(
        loading: () => CustomViewsAccess.loading,
        error: (_, _) => CustomViewsAccess.failed,
        data: (units) {
          if (units.isEmpty) return CustomViewsAccess.none;
          final isOwn =
              openId != null &&
              units.any((unit) => allottedUnitId(unit) == openId);
          return isOwn ? CustomViewsAccess.open : CustomViewsAccess.choose;
        },
      );
});

bool _isAllocation(Map unit) =>
    (unit['type'] ?? '').toString().trim().toLowerCase() == 'allocation';

/// The id that identifies an allotted flat. The server sends it as `bookingId`
/// on every row, "Allocation" rows included (the website reads it there too);
/// the other names are fallbacks.
String? allottedUnitId(Map unit) => customViewsRecordId(
  (_isAllocation(unit) ? unit['allocationId'] : null) ??
      unit['bookingId'] ??
      unit['id'] ??
      unit['_id'],
);

/// First of [keys] that the record actually carries a value for, else null.
/// The unit payload names these differently depending on where the record was
/// created, and an empty string must read as "absent" so the summary can fall
/// back to N/A rather than printing a blank row.
String? _firstValue(Map record, List<String> keys) {
  for (final key in keys) {
    final text = record[key]?.toString().trim() ?? '';
    if (text.isNotEmpty && text.toUpperCase() != 'N/A') return text;
  }
  return null;
}

/// "1 BHK · Tower A · Wing West" for a flat, or "Allotted flat" without any.
String allottedUnitSummary(Map unit) {
  final config = _firstValue(unit, const ['config']);
  final tower = _firstValue(unit, const ['tower', 'block']);
  final wing = _firstValue(unit, const ['wing']);
  final parts = [
    ?config,
    if (tower != null) 'Tower $tower',
    if (wing != null) 'Wing $wing',
  ];
  return parts.isEmpty ? 'Allotted flat' : parts.join(' · ');
}

const _submittedStatuses = {'SUBMITTED', 'APPROVED', 'COMPLETED'};

/// How many times a flat's sent selections may be changed.
const int allottedUnitRevisionLimit = 2;

/// For how many days after allotment they may be changed.
const int allottedUnitDaysLimit = 30;

/// Why a flat cannot be customised right now (see [showFlatLockedDialog]).
enum AllottedUnitLock { unavailable, revisionsUsed, windowExpired }

/// Why [unit] cannot be customised right now, or null when it can.
AllottedUnitLock? allottedUnitLock(Map unit) {
  if (allottedUnitId(unit) == null) return AllottedUnitLock.unavailable;
  if (!_submittedStatuses.contains(unit['customizationStatus'])) return null;

  final used = num.tryParse('${unit['modificationCount'] ?? 0}') ?? 0;
  if (used >= allottedUnitRevisionLimit) return AllottedUnitLock.revisionsUsed;
  final allotted = DateTime.tryParse('${unit['allotmentDate'] ?? ''}');
  if (allotted != null &&
      DateTime.now().difference(allotted).inDays > allottedUnitDaysLimit) {
    return AllottedUnitLock.windowExpired;
  }
  return null;
}

/// Opens [unit] in the wizard: its own property, number and type are fixed,
/// and nothing chosen for another flat carries over.
void openAllottedUnit(WidgetRef ref, Map unit) {
  final id = allottedUnitId(unit);
  final isAllocation = _isAllocation(unit);
  // Backend spec (3 Dec 2026): an "Allocation" flat is sent as allocationId,
  // a "Booking" / "Investor" one as bookingId.
  ref.read(customViewsBookingIdProvider.notifier).state = isAllocation
      ? null
      : id;
  ref.read(customViewsAllocationIdProvider.notifier).state = isAllocation
      ? id
      : null;
  // The unit's OWN project (the id may also arrive under `project`).
  selectCustomViewsProject(
    ref,
    customViewsProjectIdOf(unit['projectId'] ?? unit['project']),
  );
  ref.read(customViewsActiveSpaceProvider.notifier).state = null;
  ref.read(customViewsUnitNumberProvider.notifier).state = unit['unitNumber']
      ?.toString();
  ref.read(customViewsUnitProvider.notifier).state =
      unit['config']?.toString() ?? '3 BHK';
  // A unit stores its block as `block` on the CustomView record and as `tower`
  // in inventory.
  ref.read(customViewsBlockProvider.notifier).state = _firstValue(unit, const [
    'block',
    'tower',
    'blockTower',
    'towerName',
  ]);
  ref.read(customViewsWingProvider.notifier).state = _firstValue(unit, const [
    'wing',
    'wingName',
  ]);
  ref.read(customViewsEditModeProvider.notifier).state = _submittedStatuses
      .contains(unit['customizationStatus']);
  ref.read(customViewsSelectionsProvider.notifier).state = {};
  ref.read(customViewsStepProvider.notifier).state = kFirstCustomViewsStep;
}

/// Closes the open flat, so the wizard asks which one to customise.
void closeAllottedUnit(WidgetRef ref) {
  ref.read(customViewsBookingIdProvider.notifier).state = null;
  ref.read(customViewsAllocationIdProvider.notifier).state = null;
}
