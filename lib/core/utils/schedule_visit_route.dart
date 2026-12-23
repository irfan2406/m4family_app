import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// The partner's own Book Visit form (`CpSiteVisitScreen`). It saves the
/// visit with `POST /api/cp/visits`, so the visit is recorded under the
/// partner.
const String cpScheduleVisitPath = '/cp/booking/schedule-visit';

/// Partner portal: Support › Schedule Visit opens the Book Visit form, as on
/// the website (`/cp/support` sends "Schedule Visit" to
/// `/cp/booking/schedule-visit`). The shorter Schedule Visit form saves a lead
/// with source "online", which leaves the partner off the visit, so it is for
/// customer and investor accounts only.
bool isPartnerAccount(AuthState auth) =>
    (auth.user?['role'] ?? auth.role ?? '').toString().toLowerCase() == 'cp';

/// `/support/schedule-visit`: a partner is sent to [cpScheduleVisitPath];
/// everyone else stays on the Schedule Visit form.
String? scheduleVisitRedirect(BuildContext context, GoRouterState state) {
  final auth = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(authProvider);
  return isPartnerAccount(auth) ? cpScheduleVisitPath : null;
}
