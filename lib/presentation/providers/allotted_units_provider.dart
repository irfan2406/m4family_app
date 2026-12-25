import 'package:dio/dio.dart' show Response;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';

export 'package:m4_mobile/presentation/providers/custom_views_provider.dart'
    show CustomViewsLimits;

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

/// The admin's limits, taken from the same GET /api/config read as the rest
/// of the Custom Views page ([customizationPageProvider]), so opening a Custom
/// Views screen still reads the config once; reloaded with it (on open, pull
/// to refresh, admin changes). The website's defaults until it loads, or if
/// it fails.
final customViewsLimitsProvider = FutureProvider<CustomViewsLimits>((
  ref,
) async {
  final page = await ref.watch(customizationPageProvider.future);
  return page.limits;
});

/// The limits to use now: loaded, or the defaults.
CustomViewsLimits currentCustomViewsLimits(WidgetRef ref) =>
    ref.read(customViewsLimitsProvider).valueOrNull ??
    const CustomViewsLimits();

/// How many times [record]'s selections may be sent: its own
/// `submissionsAllowed` (GET /api/customization/my-units), else the admin's.
int submissionsAllowed(Map record, CustomViewsLimits limits) {
  final own = num.tryParse('${record['submissionsAllowed'] ?? ''}');
  return own != null && own.isFinite && own > 0
      ? own.toInt()
      : limits.maxSubmissions;
}

/// How many times [record]'s selections have been sent.
int submissionsUsed(Map record) =>
    (num.tryParse(
              '${record['submissionsUsed'] ?? record['modificationCount'] ?? 0}',
            ) ??
            0)
        .toInt();

/// How many more times the server says [record]'s selections may be changed
/// (`remainingEdits`), or null when it does not say.
int? remainingEditsOf(Map record) {
  final left = num.tryParse('${record['remainingEdits'] ?? ''}');
  if (left == null || !left.isFinite) return null;
  return left <= 0 ? 0 : left.toInt();
}

/// True when every allowed change of [record] is used. The server decides:
/// its `remainingEdits` when it sends one (an extra change the admin allows
/// raises it; the count of changes sent is never reset). Only without it, as
/// on the website, its `submissionsAllowed` against the changes sent so far.
bool noChangesLeft(Map record, CustomViewsLimits limits) {
  final left = remainingEditsOf(record);
  if (left != null) return left == 0;
  return submissionsUsed(record) >= submissionsAllowed(record, limits);
}

/// True when the server says the days for changing [record]'s selections
/// have passed: its `windowExpired` ([windowExpired], else the record's own,
/// from GET /api/customization/my-units). The app never counts the days: an
/// admin can allow a change after them.
bool windowClosed(Map record, {Object? windowExpired}) =>
    (windowExpired ?? record['windowExpired']) == true;

/// Why a flat cannot be customised right now (see [showFlatLockedDialog]).
enum AllottedUnitLock { unavailable, revisionsUsed, windowExpired }

/// Why [unit] cannot be customised right now, or null when it can, without
/// asking the server. A flat with no change left, or whose days have passed,
/// reads as locked here: only [checkAllottedUnit], on a tap, asks the server
/// whether a change is allowed.
AllottedUnitLock? allottedUnitLock(
  Map unit, [
  CustomViewsLimits limits = const CustomViewsLimits(),
]) {
  if (allottedUnitId(unit) == null) return AllottedUnitLock.unavailable;
  if (!_submittedStatuses.contains(unit['customizationStatus'])) return null;
  if (noChangesLeft(unit, limits)) return AllottedUnitLock.revisionsUsed;
  if (windowClosed(unit)) return AllottedUnitLock.windowExpired;
  return null;
}

/// The answer of POST /api/custom-views/{id}/want-change.
class WantChangeAnswer {
  const WantChangeAnswer({
    this.canChange = false,
    this.told = false,
    this.message,
    this.submissionsAllowed,
    this.code,
  });

  /// True: a change is allowed now.
  final bool canChange;
  final bool told;

  /// How many sends the server allows in all now, when it says.
  final int? submissionsAllowed;

  /// Why no change is allowed: [noChangesLeftCode] or [windowExpiredCode].
  final String? code;

  static const noChangesLeftCode = 'NO_CHANGES_LEFT';
  static const windowExpiredCode = 'WINDOW_EXPIRED';

  /// The server's own words, when it sent any.
  final String? message;

  static WantChangeAnswer fromResponse(Response response) {
    final body = response.data;
    if (body is! Map) return const WantChangeAnswer();
    final data = body['data'] is Map ? body['data'] as Map : const {};
    bool flag(String key) => (body[key] ?? data[key]) == true;
    final message = (body['message'] ?? data['message'])?.toString().trim();
    final allowed = num.tryParse(
      '${body['submissionsAllowed'] ?? data['submissionsAllowed'] ?? ''}',
    );
    final code = (body['code'] ?? data['code'])?.toString().trim().toUpperCase();
    return WantChangeAnswer(
      canChange: flag('canChange'),
      told: flag('told'),
      message: message == null || message.isEmpty ? null : message,
      submissionsAllowed: allowed != null && allowed.isFinite && allowed > 0
          ? allowed.toInt()
          : null,
      code: code == null || code.isEmpty ? null : code,
    );
  }
}

/// Asks the server whether one more change is allowed for the Custom Views
/// record [customizationId]. No id, or no answer, means no (as on the website).
Future<WantChangeAnswer> askWantChange(
  ApiClient api,
  String? customizationId,
) async {
  final id = customizationId?.trim() ?? '';
  if (id.isEmpty) return const WantChangeAnswer();
  try {
    return WantChangeAnswer.fromResponse(await api.wantCustomViewChange(id));
  } catch (_) {
    return const WantChangeAnswer();
  }
}

/// The website's words when no further change is allowed: [allowed] sends in
/// all, and whether M4 Family was [told].
String noChangesLeftMessage(int allowed, {bool told = false}) {
  final used = allowed - 1;
  final first = allowed <= 1
      ? "Your selections were already submitted and can't be changed."
      : "You've already used your ${used == 1 ? 'one change' : '$used changes'} "
            'after your first submission, so your selections are final.';
  return first +
      (told
          ? " We've let M4 Family know you'd like to change them."
          : ' Please contact M4 Family if something needs to change.');
}

/// The website's words when the days window has passed.
String windowExpiredMessage(CustomViewsLimits limits) =>
    'The ${limits.windowDays}-day modification window for your unit '
    'specifications has expired.';

/// What a tap on a flat may do (see [checkAllottedUnit]).
class AllottedUnitCheck {
  const AllottedUnitCheck({this.lock, this.message});

  /// Null: the flat opens.
  final AllottedUnitLock? lock;

  /// The server's message. For [AllottedUnitLock.revisionsUsed] without one,
  /// the website's words.
  final String? message;
}

/// The website's rule for changing selections already sent ([record]), on a
/// tap: when no change is left ([noChangesLeft]) or the server says the days
/// have passed ([windowClosed]), ask the server (want-change, for
/// [customizationId]) and go on only if it says yes. The server decides: its
/// code says why not, its message is shown, and a send it refuses later
/// (403) shows its own message too.
Future<AllottedUnitCheck> checkCustomViewsChange(
  ApiClient api,
  Map record,
  CustomViewsLimits limits, {
  String? customizationId,
  Object? windowExpired,
}) async {
  final usedUp = noChangesLeft(record, limits);
  final expired = windowClosed(record, windowExpired: windowExpired);
  if (!usedUp && !expired) return const AllottedUnitCheck();
  final answer = await askWantChange(api, customizationId);
  if (answer.canChange) return const AllottedUnitCheck();
  // The server's code says why; without one, what the record says.
  final noneLeft = switch (answer.code) {
    WantChangeAnswer.noChangesLeftCode => true,
    WantChangeAnswer.windowExpiredCode => false,
    _ => usedUp,
  };
  if (noneLeft) {
    return AllottedUnitCheck(
      lock: AllottedUnitLock.revisionsUsed,
      message:
          answer.message ??
          noChangesLeftMessage(
            answer.submissionsAllowed ?? submissionsAllowed(record, limits),
            told: answer.told,
          ),
    );
  }
  return AllottedUnitCheck(
    lock: AllottedUnitLock.windowExpired,
    message: answer.message,
  );
}

/// [checkCustomViewsChange] for an allotted flat from the units list, after a
/// tap. A flat not sent yet always opens.
Future<AllottedUnitCheck> checkAllottedUnit(
  ApiClient api,
  Map unit,
  CustomViewsLimits limits,
) async {
  if (allottedUnitId(unit) == null) {
    return const AllottedUnitCheck(lock: AllottedUnitLock.unavailable);
  }
  if (!_submittedStatuses.contains(unit['customizationStatus'])) {
    return const AllottedUnitCheck();
  }
  return checkCustomViewsChange(
    api,
    unit,
    limits,
    customizationId: unit['customizationId']?.toString(),
  );
}

/// The website's words after a send, from the `remainingEdits` the server
/// returns with it (top level, else under data); null when it returns none.
String? remainingEditsNote(Object? body) {
  if (body is! Map) return null;
  final data = body['data'];
  final source = body['remainingEdits'] != null
      ? body
      : (data is Map ? data : const {});
  final left = remainingEditsOf(source);
  if (left == null) return null;
  return left > 0
      ? 'You can change them ${left == 1 ? 'one more time' : '$left more times'}.'
      : 'These selections are now final.';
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

/// What was already saved for [flat], ready for the wizard's selections
/// (web parity: reopening a flat brings back its choices). [records] is the
/// `data` list of GET /api/custom-views/my. Null when nothing was saved.
Map<String, dynamic>? savedSelectionsForFlat(Object? records, Map flat) {
  if (records is! List) return null;
  final flatId = allottedUnitId(flat);
  final projectId = customViewsProjectIdOf(
    flat['projectId'] ?? flat['project'],
  );
  Map? saved;
  for (final record in records.whereType<Map>()) {
    final recordId =
        customViewsRecordId(record['allocationId']) ??
        customViewsRecordId(record['bookingId']);
    if (recordId == flatId) {
      saved = record;
      break;
    }
    // Older records carry no flat id: only this property's one counts.
    if (recordId == null &&
        projectId != null &&
        customViewsProjectIdOf(record['project']) == projectId) {
      saved ??= record;
    }
  }
  final selections = saved?['selections'];
  if (saved == null || selections is! Map) return null;
  final sel = Map<String, dynamic>.from(selections);
  final space = saved['space']?.toString();
  if (space != null) {
    sel['space'] ??= space;
    sel['spaces'] ??= space
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
  return sel;
}
