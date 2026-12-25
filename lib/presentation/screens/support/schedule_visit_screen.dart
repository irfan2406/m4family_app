import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;

import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';
import 'package:m4_mobile/presentation/widgets/portal_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/core/utils/ist_time.dart';

class ScheduleVisitScreen extends ConsumerStatefulWidget {
  const ScheduleVisitScreen({super.key});

  @override
  ConsumerState<ScheduleVisitScreen> createState() =>
      _ScheduleVisitScreenState();
}

class _ScheduleVisitScreenState extends ConsumerState<ScheduleVisitScreen> {
  final _notesController = TextEditingController();
  // Asked for only when the account has no phone number saved (_needsPhone).
  // A partner never sees this form: Support › Schedule Visit opens their Book
  // Visit form instead (schedule_visit_route.dart).
  final _phoneController = TextEditingController();
  String? _phoneError;

  String? _selectedProjectId;
  DateTime? _scheduledAt;

  /// VISIT TYPE: in person at the property, or a video call. Sent as the
  /// lead's `interest` ("Site Visit" | "Video Call", both taken by
  /// POST /api/leads with visitDate / visitTime), as the investor and guest
  /// property pages do.
  static const visitTypes = ['Site Visit', 'Video Call'];
  String _visitType = 'Site Visit';
  bool _isProjectDropdownOpen = false;
  bool _isSubmitting = false;

  /// A customer / investor account with no phone number saved. The visit
  /// request needs one, so the form asks for it in that case only.
  bool get _needsPhone {
    final phone = ref.read(authProvider).user?['phone']?.toString().trim();
    return phone == null || phone.isEmpty;
  }

  @override
  void dispose() {
    _notesController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  // Web parity: a single combined "Schedule" trigger opening the same
  // absolute-date wheel picker used by the CP video call / site visit forms
  // (matches web's IOSDateTimePicker), instead of separate DATE/TIME fields.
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
    if (_isSubmitting) return; // one request at a time
    // No phone on the account: the number typed above is required.
    if (_needsPhone) {
      final phoneErr = Validators.phoneError(_phoneController.text);
      setState(() => _phoneError = phoneErr);
      if (phoneErr != null) return;
    }
    // Customer / investor: only Property + Schedule are required; their client
    // details come from the logged-in account, as on their web page.
    if (_selectedProjectId == null || _scheduledAt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFC65B46),
          content: Text('Please fill in all required fields'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final apiClient = ref.read(apiClientProvider);
      final authUser = ref.read(authProvider).user;

      final String visitDetails =
          "Visit type: $_visitType. Date: ${DateFormat('yyyy-MM-dd').format(_scheduledAt!)}, Time: ${DateFormat('hh:mm a').format(_scheduledAt!)}. Notes: ${_notesController.text}";

      final response = await apiClient.submitLead({
        // The client is the signed-in customer / investor.
        'name':
            authUser?['fullName']?.toString() ??
            authUser?['username']?.toString() ??
            'App User',
        // The number typed above when the account has none, else the account's.
        'phone': _phoneController.text.trim().isNotEmpty
            ? _phoneController.text.trim()
            : (authUser?['phone']?.toString() ?? ''),
        // The VISIT TYPE picked above: "Site Visit" or "Video Call".
        'interest': _visitType,
        // Only ever send a real ObjectId (CastToObjectId/BSONError otherwise).
        if ((_selectedProjectId?.length ?? 0) == 24)
          'projectId': _selectedProjectId,
        'message': visitDetails,
        // The visit's own date and time (India), the fields POST /api/leads
        // takes for a Site Visit or Video Call, so the M4 team sees them on
        // the lead.
        'visitDate': istDate(_scheduledAt!),
        'visitTime': istTime(_scheduledAt!),
        // Server-side enum: source = online | cp | walk-in | referral | other.
        'source': 'online',
      });

      if (!mounted) return;

      if (response.data['status'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF163A2C),
            content: Text(
              _visitType == 'Video Call'
                  ? 'Video call scheduled successfully! We will contact you soon.'
                  : 'Visit scheduled successfully! We will contact you soon.',
            ),
          ),
        );
        Navigator.pop(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(
              response.data['message'] ?? 'Failed to schedule visit',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFC65B46),
          content: Text(
            friendlyApiError(
              e,
              fallback: 'Could not schedule the visit. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);

    return NavAutoHideScope(
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        extendBody: true,
        // The portal's own nav: this used to be the customer pill whatever
        // portal opened the screen.
        bottomNavigationBar: const PortalBottomNav(),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          // A 48dp tap area round the same 34dp circle, centred where the
          // circle always sat (8 + 56 / 2 = the old 16 + 40 / 2).
          leadingWidth: 64,
          leading: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Center(
              child: MinTapArea(
                label: 'Back',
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
          title: Column(
            children: [
              Text(
                'SCHEDULE VISIT',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Note — web parity: light tinted card (bg-primary/5) with a
              // soft shadow, a dark rounded icon box, and dark body text.
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.08),
                  ),
                  boxShadow: Theme.of(context).brightness == Brightness.dark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.onSurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        LucideIcons.info,
                        color: Theme.of(context).colorScheme.surface,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'NOTE: OUR RELATIONSHIP MANAGER WILL CONTACT YOU WITHIN 2 HOURS TO CONFIRM YOUR SCHEDULE.',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withOpacity(0.7),
                          letterSpacing: 0.2,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ).animate().fadeIn().slideY(begin: -0.1),
              const SizedBox(height: 32),

              // Starts at Select Property, matching the customer / investor
              // web page.
              // Customer / investor whose account has no phone saved: the API
              // needs one, so ask for it here (the visit used to fail with an
              // error instead).
              if (_needsPhone) ...[
                _buildLabel('PHONE NUMBER'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _phoneController,
                  hint: '+91 XXXXX XXXXX',
                  icon: LucideIcons.phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: Validators.phoneFormatters,
                  errorText: _phoneError,
                ),
                const SizedBox(height: 24),
              ],
              // Site visit or video call, as on the partner Book Visit form.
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
              const SizedBox(height: 24),
              // Web parity: fine-print line below the SECURE BOOKING button.
              // Pick-up and drop is for visiting the site, so a video call
              // does not show it.
              if (_visitType == 'Site Visit')
                Center(
                  child: Text(
                    '* PICK-UP AND DROP FACILITY INCLUDED FOR PREMIUM TIER MEMBERS.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.gelasio(
                      fontSize: 8,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withOpacity(0.68),
                      letterSpacing: 2,
                      height: 1.6,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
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
    String? errorText,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Web parity: a bright "enabled-looking" card (bg-card + shadow-xl)
    // instead of a near-invisible tinted fill — InputDecoration alone can't
    // draw a drop shadow, so this wraps the field in a shadowed Container.
    final field = Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: errorText != null
              ? const Color(0xFFC65B46)
              : (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
                  0.06,
                ),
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
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        // Type-blocking, as on the app's other forms: letters only in a name,
        // digits only in a number.
        inputFormatters: inputFormatters,
        style: GoogleFonts.inter(
          color: isDark ? Colors.white : const Color(0xFF155A4F),
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
        decoration: InputDecoration(
          // The global inputDecorationTheme sets filled:true. With every border
          // removed below, InputDecorator paints that fill as a plain square
          // rect on top of the rounded Container, squaring off its corners
          // (which is why only the dropdowns looked rounded). Opt out and let
          // the Container draw the rounded surface.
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
    ).animate().fadeIn(delay: 100.ms);

    if (errorText == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        field,
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Text(
            errorText,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFC65B46),
            ),
          ),
        ),
      ],
    );
  }

  // Web parity: SelectItem renders `{proj.title} - {proj.location.name}`.
  String _projectLabel(dynamic p) {
    final title = (p['title'] ?? '').toString();
    final loc = p['location'];
    final locName = loc is Map ? (loc['name']?.toString() ?? '') : '';
    return (locName.isNotEmpty ? '$title - $locName' : title).toUpperCase();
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
                // Flexed: a long project name, or a larger system font, used
                // to push the chevron off the right edge.
                Expanded(
                  child: Text(
                    selectedProject != null
                        ? _projectLabel(selectedProject)
                        : 'CHOOSE PROPERTY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                      _projectLabel(project),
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

  /// SITE VISIT / VIDEO CALL choice, like the partner Book Visit form: the
  /// picked one is filled deep green with a cream label, the other stays a
  /// cream field like the rest of this form.
  Widget _buildVisitTypeToggle() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    return Row(
      children: [
        for (final type in visitTypes) ...[
          Expanded(
            child: Semantics(
              button: true,
              selected: _visitType == type,
              child: GestureDetector(
                onTap: () => setState(() => _visitType = type),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 52,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: _visitType == type
                        ? ink
                        : (isDark
                              ? const Color(0xFF141B3A)
                              : const Color(0xFFF4EFE3)),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: ink.withOpacity(_visitType == type ? 1 : 0.06),
                    ),
                    boxShadow: isDark || _visitType == type
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.06),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      type.toUpperCase(),
                      maxLines: 1,
                      style: GoogleFonts.gelasio(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: _visitType == type
                            ? (isDark ? Colors.black : const Color(0xFFF4EFE3))
                            : ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (type != visitTypes.last) const SizedBox(width: 12),
        ],
      ],
    ).animate().fadeIn(delay: 200.ms);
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _isSubmitting ? null : _submit,
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? Colors.white : const Color(0xFF0C312B),
          foregroundColor: isDark ? Colors.black : const Color(0xFFF4EFE3),
          disabledBackgroundColor:
              (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
                0.7,
              ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: _isSubmitting
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator.adaptive(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isDark ? Colors.black : const Color(0xFFF4EFE3),
                  ),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'SECURE BOOKING',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.gelasio(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    LucideIcons.send,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                    size: 16,
                  ),
                ],
              ),
      ),
    ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.2);
  }
}
