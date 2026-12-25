import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// Whether the signed-in account is an investor (role "investor").
bool isInvestorAccount(AuthState auth) =>
    (auth.user?['role'] ?? auth.role ?? '').toString().toLowerCase() ==
    'investor';

/// Opens [projectId] on the investor property page, the one investor Home
/// opens, so an investor sees the same page from every list (the Properties
/// tab and the community pages opened the customer page instead). [project]
/// is the card's data, shown at once while the page loads.
void openInvestorProject(
  BuildContext context,
  String projectId,
  Object? project,
) {
  context.push(
    '/investor/projects/$projectId',
    extra: project is Map ? Map<String, dynamic>.from(project) : null,
  );
}
