import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/utils/ist_time.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';

/// Web `/cp/booking/site-visit` & `/cp/booking/schedule-visit`
/// (`app/(cp)/cp/booking/schedule-visit/page.tsx`) — "Site Visit / Protocol
/// Verification": Full Name, Phone Number, Select Project, Handled By
/// (Employee), a single combined Schedule date+time trigger, Additional
/// Notes, Secure Booking.
class CpSiteVisitScreen extends ConsumerStatefulWidget {
  const CpSiteVisitScreen({super.key});

  @override
  ConsumerState<CpSiteVisitScreen> createState() => _CpSiteVisitScreenState();
}

class _CpSiteVisitScreenState extends ConsumerState<CpSiteVisitScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _notesController = TextEditingController();
  final _emailController = TextEditingController();

  String? _selectedProjectId;
  String? _employeeId;
  List<Map<String, dynamic>> _employees = [];
  DateTime? _scheduledAt;
  bool _isProjectDropdownOpen = false;
  bool _isEmployeeDropdownOpen = false;
  bool _submitting = false;
  // Web parity: the booking dialog offers VIDEO CALL / SITE VISIT.
  String _visitType = 'Site Visit';
  String? _otherEmployeeName;

  @override
  void initState() {
    super.initState();
    _fetchEmployees();
  }

  Future<void> _fetchEmployees() async {
    try {
      final res = await ref.read(apiClientProvider).getCpEmployees();
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is List) {
        if (!mounted) return;
        setState(() {
          _employees = (body['data'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  // Web parity: a single combined "Schedule" trigger opening the same
  // absolute-date wheel picker used by the CP video call form (matches web's
  // IOSDateTimePicker), instead of separate DATE/TIME fields.
  Future<void> _pickScheduleDateTime() async {
    final now = DateTime.now();
    // No past slots. A site visit is never booked for today (the form itself
    // promises a confirmation call within 2 hours), and `temp` already
    // defaults to tomorrow — so floor the wheels at midnight tomorrow. This
    // also drops the part-elapsed current month/day from the month/day lists.
    final minSchedule = DateTime(now.year, now.month, now.day + 1);
    DateTime temp = _scheduledAt ?? now.add(const Duration(days: 1));
    if (temp.isBefore(minSchedule)) temp = now.add(const Duration(days: 1));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final result = await showM4Sheet<DateTime>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: dateSheetPadding(sheetCtx),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.15),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'SELECT DATE & TIME',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                  color: isDark ? Colors.white : const Color(0xFF155A4F),
                ),
              ),
            ),
            const SizedBox(height: 8),
            WheelDateTimePicker(
              initial: temp,
              minDate: minSchedule,
              isDark: isDark,
              onChanged: (dt) => temp = dt,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      side: BorderSide(
                        color: (isDark ? Colors.white : const Color(0xFF0C312B))
                            .withOpacity(0.2),
                      ),
                      foregroundColor: isDark
                          ? Colors.white
                          : const Color(0xFF0C312B),
                    ),
                    child: Text(
                      'CANCEL',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheetCtx, temp),
                    style: FilledButton.styleFrom(
                      backgroundColor: isDark
                          ? Colors.white
                          : const Color(0xFF0C312B),
                      foregroundColor: isDark
                          ? Colors.black
                          : const Color(0xFFF4EFE3),
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      'CONFIRM',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _scheduledAt = result);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() ||
        _selectedProjectId == null ||
        (_employeeId == null && _otherEmployeeName == null) ||
        _scheduledAt == null) {
      _showMessage('Please complete all fields');
      return;
    }
    // The catalog falls back to placeholder projects (slug ids like 'cledor')
    // while the bloated projects endpoint is still loading. Booking one can
    // only fail server-side with `Cast to ObjectId failed`, so stop here and
    // say what's actually happening rather than surfacing a BSON error.
    if (_selectedProjectId!.length != 24) {
      _showMessage(
        'Still loading the live property list — please wait a moment, '
        'then reselect the property.',
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final apiClient = ref.read(apiClientProvider);

      // Registration → visit = ONE lead: the CP registration flow already
      // POSTed this customer as a lead, so PATCH that lead (interest /
      // schedule / notes) instead of leaving it untouched. A failed patch
      // never blocks the visit below.
      final leadId = GoRouterState.of(context).uri.queryParameters['leadId'];
      String? leadErr;
      if (leadId != null && leadId.isNotEmpty) {
        // `_scheduledAt` is device-local; the server expects India time.
        try {
          final pres = await apiClient.updateLead(leadId, {
            // Server enum: Site Visit | Video Call (same values as _visitType).
            'interest': _visitType,
            'visitDate': istDate(_scheduledAt!),
            'visitTime': istTime(_scheduledAt!),
            if (_notesController.text.trim().isNotEmpty)
              'notes': _notesController.text.trim(),
          });
          final pok = pres.data is Map &&
              (pres.data as Map)['status'] == true;
          if (!pok) {
            leadErr = pres.data is Map
                ? (pres.data as Map)['message']?.toString()
                : null;
          }
        } catch (e) {
          leadErr = e is DioException && e.response?.data is Map
              ? (e.response!.data as Map)['message']?.toString()
              : null;
          leadErr ??= 'Could not update the registration lead';
        }
      }

      // Web parity: `POST /api/cp/visits`. employeeId is optional — send it
      // only when a real employee was picked; for a typed-in handler ("+ Other")
      // send employeeName instead. Exactly one is sent, and never the literal
      // "other".
      final res = await apiClient.createCpVisit({
        'projectId': _selectedProjectId,
        if (_employeeId != null && _employeeId!.isNotEmpty)
          'employeeId': _employeeId,
        if ((_employeeId == null || _employeeId!.isEmpty) &&
            (_otherEmployeeName?.trim().isNotEmpty ?? false))
          'employeeName': _otherEmployeeName!.trim(),
        // India time WITH its offset: a bare toIso8601String() carries none,
        // so a UTC server stored the visit 5½ hours off.
        'visitDate': istIsoTimestamp(_scheduledAt!),
        'clientName': _nameController.text.trim(),
        'clientPhone': _phoneController.text.trim(),
        'clientEmail': _emailController.text.trim(),
        'visitType': _visitType,
        // New field: the wall-clock visit time (same format the lead PATCH
        // above sends), so the visit carries its own time independent of the
        // ISO visitDate.
        'visitTime': istTime(_scheduledAt!),
        'notes': _notesController.text.trim(),
      });

      if (!mounted) return;
      final ok = res.data is Map && (res.data as Map)['status'] == true;
      if (ok) {
        _showMessage(
          leadErr == null
              ? 'Visit scheduled successfully!'
              : 'Visit scheduled, but the lead update failed: $leadErr',
          success: leadErr == null,
        );
        Navigator.pop(context);
      } else {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        _showMessage(msg ?? 'Failed to schedule visit');
      }
    } catch (e) {
      if (!mounted) return;
      _showMessage(_errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// The API explains *why* it rejected a request in `message` — surface that
  /// instead of dumping the raw DioException (which said nothing useful and
  /// filled the screen).
  String _errorText(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return 'Connection problem. Please try again.';
      }
    }
    return 'Could not schedule the visit. Please try again.';
  }

  /// Red on failure, green on success.
  void _showMessage(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFF4EFE3),
            ),
          ),
          backgroundColor: success
              ? const Color(0xFF163A2C)
              : const Color(0xFFC65B46),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Center(
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withOpacity(0.05),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.1),
                  ),
                ),
                child: Icon(
                  LucideIcons.chevronLeft,
                  color: Theme.of(context).colorScheme.onSurface,
                  size: 16,
                ),
              ),
            ),
          ),
        ),
        title: Text(
          'SITE VISIT',
          style: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
            letterSpacing: 0,
          ),
        ),
      ),
      body: Container(
        color: Colors.transparent,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF141B3A)
                        : const Color(0xFF0C312B),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons.info,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          'NOTE: OUR MANAGER WILL CONTACT YOU WITHIN 2 HOURS TO CONFIRM YOUR SCHEDULE.',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                            letterSpacing: 0.2,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ).animate().fadeIn().slideY(begin: -0.1),
                const SizedBox(height: 32),

                _buildLabel('FULL NAME'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _nameController,
                  hint: 'Enter Full Name',
                  icon: LucideIcons.user,
                  keyboardType: TextInputType.name,
                  inputFormatters: Validators.nameFormatters,
                  validator: (v) => Validators.nameError(v),
                ),
                const SizedBox(height: 24),

                _buildLabel('PHONE NUMBER'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _phoneController,
                  hint: 'Enter Mobile Number',
                  icon: LucideIcons.phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: Validators.phoneFormatters,
                  validator: (v) => Validators.phoneError(v),
                ),
                const SizedBox(height: 24),

                // Web parity: optional e-mail on the booking form.
                _buildLabel('E-MAIL'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _emailController,
                  hint: 'Enter Email Address',
                  icon: LucideIcons.mail,
                  keyboardType: TextInputType.emailAddress,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? null
                      : Validators.emailError(v),
                ),
                const SizedBox(height: 24),

                // Web parity: VIDEO CALL / SITE VISIT segmented choice.
                _buildLabel('VISIT TYPE'),
                const SizedBox(height: 12),
                _buildVisitTypeToggle(),
                const SizedBox(height: 24),

                _buildLabel('SELECT PROPERTY'),
                const SizedBox(height: 12),
                projectsAsync.when(
                  data: (projects) => _buildDropdown(projects),
                  loading: () => const Center(
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  ),
                  error: (e, s) => Text(
                    'Error loading properties',
                    style: TextStyle(color: Colors.red[400]),
                  ),
                ),
                const SizedBox(height: 24),

                _buildLabel('HANDLED BY (EMPLOYEE)'),
                const SizedBox(height: 12),
                _buildEmployeeDropdown(),
                const SizedBox(height: 24),

                _buildLabel('SCHEDULE'),
                const SizedBox(height: 12),
                _buildPickerButton(
                  text: _scheduledAt == null
                      ? 'SELECT DATE & TIME'
                      : '${DateFormat('dd MMM yyyy').format(_scheduledAt!)}, ${DateFormat('hh:mm a').format(_scheduledAt!)}',
                  icon: LucideIcons.calendar,
                  onTap: _pickScheduleDateTime,
                ),
                const SizedBox(height: 24),

                _buildLabel('ADDITIONAL NOTES'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _notesController,
                  hint: 'Enter Specific Requirements',
                  maxLines: 4,
                ),
                const SizedBox(height: 48),

                _buildSubmitButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// VIDEO CALL / SITE VISIT choice. Selected fills deep green with a cream
  /// label; unselected stays on the cream card with green ink.
  Widget _buildVisitTypeToggle() {
    const options = ['Video Call', 'Site Visit'];
    return Row(
      children: [
        for (final o in options) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _visitType = o),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _visitType == o
                      ? const Color(0xFF0C312B)
                      : const Color(0xFFF4EFE3),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD4CFBC)),
                ),
                child: Text(
                  o.toUpperCase(),
                  style: GoogleFonts.gelasio(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: _visitType == o
                        ? const Color(0xFFF4EFE3)
                        : const Color(0xFF163A2C),
                  ),
                ),
              ),
            ),
          ),
          if (o != options.last) const SizedBox(width: 12),
        ],
      ],
    );
  }

  /// Web parity: "+ Other (Type Name)" lets a CP hand the visit to someone who
  /// is not in the employee list. The typed name is kept locally and submitted
  /// as `employeeName`; `employeeId` stays null for that case.
  Future<void> _promptOtherEmployee() async {
    final controller = TextEditingController(text: _otherEmployeeName ?? "");
    final name = await showM4Dialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF4EFE3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          "HANDLED BY",
          style: GoogleFonts.gelasio(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: const Color(0xFF163A2C),
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          style: GoogleFonts.inter(
            fontSize: 15,
            color: const Color(0xFF163A2C),
          ),
          decoration: InputDecoration(
            hintText: "Enter Employee Name",
            hintStyle: GoogleFonts.inter(
              color: const Color(0xFF163A2C).withValues(alpha: 0.5),
            ),
            filled: true,
            fillColor: const Color(0xFFF4EFE3),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: const BorderSide(color: Color(0xFFD4CFBC)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: const BorderSide(color: Color(0xFF163A2C)),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "CANCEL",
              style: GoogleFonts.gelasio(
                color: const Color(0xFF163A2C),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                fontSize: 12,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(
              "DONE",
              style: GoogleFonts.gelasio(
                color: const Color(0xFF0C312B),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (name != null && name.isNotEmpty) {
      setState(() {
        _otherEmployeeName = name;
        _employeeId = null;
      });
    }
  }

  Widget _buildLabel(String label) {
    return Text(
      label,
      style: GoogleFonts.gelasio(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface.withOpacity(0.65),
        letterSpacing: 2,
      ),
    ).animate().fadeIn().slideX(begin: -0.1);
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    IconData? icon,
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Web parity: a bright "enabled-looking" card (bg-card + shadow-xl)
    // instead of a near-invisible tinted fill — InputDecoration alone can't
    // draw a drop shadow, so this wraps the field in a shadowed Container.
    //
    // No per-field error text is rendered. Submitting an empty form should
    // surface only the "Please complete all fields" toast from _submit(),
    // not a red line under every field. The FormField is still here purely
    // so _formKey.currentState!.validate() keeps seeing these validators and
    // keeps returning false, which is what fires that toast. The TextField
    // deliberately has no onChanged -> the Form's onUserInteraction
    // autovalidate never marks these fields as interacted, so nothing can
    // turn red as the user types either.
    return FormField<String>(
      validator: (_) => validator?.call(controller.text),
      builder: (field) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.06),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
          ),
          child: TextField(
            controller: controller,
            maxLines: maxLines,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: GoogleFonts.inter(
              color: isDark ? Colors.white : const Color(0xFF155A4F),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              // The global inputDecorationTheme sets filled:true. With every
              // border removed below, InputDecorator paints that fill as a
              // plain square rect on top of the rounded Container, squaring
              // off its corners. Opt out and let the Container draw the
              // rounded surface.
              filled: false,
              hintText: hint,
              hintStyle: GoogleFonts.inter(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.68),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
              prefixIcon: icon != null
                  ? Icon(
                      icon,
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.6),
                      size: 18,
                    )
                  : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 16,
                horizontal: 20,
              ),
            ),
          ),
        );
      },
    ).animate().fadeIn(delay: 100.ms);
  }

  Widget _buildDropdown(List<dynamic> projects) {
    final selectedProject = projects.firstWhere(
      (p) => p['_id'] == _selectedProjectId,
      orElse: () => null,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        GestureDetector(
          onTap: () =>
              setState(() => _isProjectDropdownOpen = !_isProjectDropdownOpen),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isProjectDropdownOpen
                    ? (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.2)
                    : (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.06),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  selectedProject != null
                      ? selectedProject['title'].toString().toUpperCase()
                      : 'CHOOSE PROPERTY',
                  style: GoogleFonts.inter(
                    color: selectedProject != null
                        ? (isDark ? Colors.white : const Color(0xFF0C312B))
                        : (isDark ? Colors.white : const Color(0xFF0C312B))
                              .withOpacity(0.68),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
                Icon(
                  _isProjectDropdownOpen
                      ? LucideIcons.chevronUp
                      : LucideIcons.chevronDown,
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.6),
                  size: 18,
                ),
              ],
            ),
          ),
        ),
        if (_isProjectDropdownOpen)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(16),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.05),
              ),
            ),
            child: Column(
              children: projects.map((project) {
                final isSelected = _selectedProjectId == project['_id'];
                return InkWell(
                  onTap: () {
                    setState(() {
                      _selectedProjectId = project['_id'];
                      _isProjectDropdownOpen = false;
                    });
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? (isDark ? Colors.white : const Color(0xFF0C312B))
                                .withOpacity(0.05)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      (project['title'] ?? '').toString().toUpperCase(),
                      style: GoogleFonts.inter(
                        color: isSelected
                            ? (isDark ? Colors.white : const Color(0xFF0C312B))
                            : (isDark
                                  ? Colors.white70
                                  : const Color(0xFF0C312B)),
                        fontSize: 11,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.05, end: 0),
      ],
    );
  }

  Widget _buildEmployeeDropdown() {
    final selectedEmployee = _employees.firstWhere(
      (e) => e['_id'] == _employeeId,
      orElse: () => {},
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        GestureDetector(
          onTap: () => setState(
            () => _isEmployeeDropdownOpen = !_isEmployeeDropdownOpen,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isEmployeeDropdownOpen
                    ? (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.2)
                    : (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.06),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  selectedEmployee.isNotEmpty
                      ? (selectedEmployee['name'] ?? '')
                            .toString()
                            .toUpperCase()
                      : (_otherEmployeeName ?? 'SELECT EMPLOYEE').toUpperCase(),
                  style: GoogleFonts.inter(
                    color:
                        selectedEmployee.isNotEmpty ||
                            _otherEmployeeName != null
                        ? (isDark ? Colors.white : const Color(0xFF0C312B))
                        : (isDark ? Colors.white : const Color(0xFF0C312B))
                              .withOpacity(0.68),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
                Icon(
                  _isEmployeeDropdownOpen
                      ? LucideIcons.chevronUp
                      : LucideIcons.chevronDown,
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.6),
                  size: 18,
                ),
              ],
            ),
          ),
        ),
        if (_isEmployeeDropdownOpen)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(16),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.05),
              ),
            ),
            child: Column(
              children: [
                ..._employees.map((emp) {
                  final isSelected = _employeeId == emp['_id'];
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _employeeId = emp['_id']?.toString();
                        _otherEmployeeName = null;
                        _isEmployeeDropdownOpen = false;
                      });
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? (isDark ? Colors.white : const Color(0xFF0C312B))
                                  .withOpacity(0.05)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${(emp['name'] ?? '').toString().toUpperCase()}${emp['phone'] != null ? ' (${emp['phone']})' : ''}',
                        style: GoogleFonts.inter(
                          color: isSelected
                              ? (isDark
                                    ? Colors.white
                                    : const Color(0xFF0C312B))
                              : (isDark
                                    ? Colors.white70
                                    : const Color(0xFF0C312B)),
                          fontSize: 11,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  );
                }),
                // Web parity: lets a CP name someone not in the employee list. The typed
                // name is submitted as the handler instead of an employeeId.
                InkWell(
                  onTap: () {
                    setState(() => _isEmployeeDropdownOpen = false);
                    _promptOtherEmployee();
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: const Color(0xFFD4CFBC).withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                    child: Text(
                      '+ OTHER (TYPE NAME)',
                      style: GoogleFonts.gelasio(
                        color: isDark
                            ? const Color(0xFFF4EFE3)
                            : const Color(0xFF163A2C),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.05, end: 0),
      ],
    );
  }

  Widget _buildPickerButton({
    required String text,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPlaceholder = text.contains('SELECT');
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.06),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.6),
              size: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: GoogleFonts.inter(
                  color: isPlaceholder
                      ? (isDark ? Colors.white : const Color(0xFF0C312B))
                            .withOpacity(0.68)
                      : (isDark ? Colors.white : const Color(0xFF0C312B)),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.45),
              size: 16,
            ),
          ],
        ),
      ),
    ).animate().fadeIn(delay: 300.ms);
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _submitting ? null : _submit,
        style: ElevatedButton.styleFrom(
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? Colors.white
              : const Color(0xFF0C312B),
          foregroundColor: Theme.of(context).brightness == Brightness.dark
              ? Colors.black
              : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: _submitting
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator.adaptive(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).brightness == Brightness.dark
                        ? Colors.black
                        : const Color(0xFFF4EFE3),
                  ),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: Text(
                        'SECURE BOOKING',
                        style: GoogleFonts.gelasio(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    LucideIcons.send,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF0C312B)
                        : Colors.white,
                    size: 16,
                  ),
                ],
              ),
      ),
    ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.2);
  }
}
