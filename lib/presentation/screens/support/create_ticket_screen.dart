import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/support_provider.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:file_picker/file_picker.dart';

class CreateTicketScreen extends ConsumerStatefulWidget {
  const CreateTicketScreen({super.key});

  @override
  ConsumerState<CreateTicketScreen> createState() => _CreateTicketScreenState();
}

class _CreateTicketScreenState extends ConsumerState<CreateTicketScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  // The backend's category code (web parity) — the label is display only.
  // Sending the label ("Project / Possession") made every ticket fail (400).
  String _selectedCategory = 'Project';
  String _selectedPriority = 'Medium';
  List<String> _selectedFilePaths = [];

  /// Which select menu is open (its title), so its field shows the green ring.
  String? _openPicker;

  static const List<_TicketChoice> _categories = [
    _TicketChoice('Billing', 'Payment & Billing', icon: LucideIcons.creditCard),
    _TicketChoice(
      'Project',
      'Property / Possession',
      icon: LucideIcons.building2,
    ),
    _TicketChoice('Technical', 'Legal & Technical', icon: LucideIcons.scale),
    _TicketChoice('Other', 'General Query', icon: LucideIcons.helpCircle),
  ];

  static const List<_TicketChoice> _priorities = [
    _TicketChoice('Low', 'Low', dot: Color(0xFF65AEA0)),
    _TicketChoice('Medium', 'Medium', dot: Color(0xFF155A4F)),
    _TicketChoice('High', 'High', dot: Color(0xFFC65B46)),
  ];

  static String _labelOf(List<_TicketChoice> list, String value) =>
      list.firstWhere((c) => c.value == value, orElse: () => list.first).label;

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final success = await ref
        .read(supportProvider.notifier)
        .createTicket(
          subject: _subjectController.text.trim(),
          category: _selectedCategory,
          message: _messageController.text.trim(),
          priority: _selectedPriority,
          // A ticket takes one file.
          attachment: _selectedFilePaths.isEmpty
              ? null
              : _selectedFilePaths.first,
        );

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF163A2C),
            content: Text('Ticket raised successfully!'),
          ),
        );
        Navigator.pop(context);
      } else {
        final error = ref.read(supportProvider).error;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFC65B46),
            content: Text(error ?? 'Failed to raise ticket'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLoading = ref.watch(supportProvider).isLoading;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF141B3A)
          : const Color(0xFFF4EFE3),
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
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.05),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: (isDark ? Colors.white : const Color(0xFF0C312B))
                        .withOpacity(0.1),
                  ),
                ),
                child: Icon(
                  LucideIcons.chevronLeft,
                  color: isDark ? Colors.white : const Color(0xFF0C312B),
                  size: 16,
                ),
              ),
            ),
          ),
        ),
        title: Column(
          children: [
            Text(
              'NEW TICKET',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF155A4F),
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildLabel('SUBJECT', isDark),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _subjectController,
                hint: 'Enter Issue Summary',
                isDark: isDark,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Please enter a subject' : null,
              ),

              const SizedBox(height: 32),

              // Side by side only where "PROPERTY / POSSESSION" fits; on a
              // phone each gets the full width (it read "PROPERTY / POS…").
              LayoutBuilder(
                builder: (context, box) {
                  final category = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildLabel('CATEGORY', isDark),
                      const SizedBox(height: 12),
                      _buildSelectField(
                        label: _labelOf(_categories, _selectedCategory),
                        isDark: isDark,
                        open: _openPicker == 'SELECT CATEGORY',
                        onTap: (anchor) => _pick(
                          anchor: anchor,
                          title: 'SELECT CATEGORY',
                          choices: _categories,
                          current: _selectedCategory,
                          onPicked: (v) =>
                              setState(() => _selectedCategory = v),
                        ),
                      ),
                    ],
                  );
                  final priority = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildLabel('PRIORITY', isDark),
                      const SizedBox(height: 12),
                      _buildSelectField(
                        label: _labelOf(_priorities, _selectedPriority),
                        dot: _priorities
                            .firstWhere((c) => c.value == _selectedPriority)
                            .dot,
                        isDark: isDark,
                        open: _openPicker == 'SELECT PRIORITY',
                        onTap: (anchor) => _pick(
                          anchor: anchor,
                          title: 'SELECT PRIORITY',
                          choices: _priorities,
                          current: _selectedPriority,
                          onPicked: (v) =>
                              setState(() => _selectedPriority = v),
                        ),
                      ),
                    ],
                  );
                  if (box.maxWidth < 400) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        category,
                        const SizedBox(height: 24),
                        priority,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: category),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: priority),
                    ],
                  );
                },
              ),

              const SizedBox(height: 32),

              _buildLabel('MESSAGE', isDark),
              const SizedBox(height: 12),
              _buildTextField(
                controller: _messageController,
                hint: 'Enter Detailed Description',
                isDark: isDark,
                maxLines: 5,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Please enter a message' : null,
              ),

              const SizedBox(height: 32),

              // Web parity: one file (a picture or a PDF), uploaded first and
              // sent as the ticket's `attachment`.
              _buildLabel('ATTACHMENTS', isDark),
              const SizedBox(height: 12),
              _buildAttachmentSection(isDark),

              const SizedBox(height: 24),

              // Info Banner (at bottom like web)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.03),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (isDark ? Colors.white : const Color(0xFF0C312B))
                        .withOpacity(0.05),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.info,
                      color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                      size: 20,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'OUR CONCIERGE TEAM TYPICALLY RESPONDS WITHIN 24-48 BUSINESS HOURS. FOR URGENT MATTERS, PLEASE CALL THE DIRECT SERVICE LINE.',
                        style: GoogleFonts.inter(
                          color: isDark
                              ? Colors.white38
                              : const Color(0xFF155A4F),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 48),
              _buildSubmitButton(isLoading, isDark),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String label, bool isDark) {
    return Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: isDark ? Colors.white24 : const Color(0x730C312B),
        letterSpacing: 1,
      ),
    ).animate().fadeIn().slideX(begin: -0.1);
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required bool isDark,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      validator: validator,
      style: GoogleFonts.inter(
        color: isDark ? Colors.white : const Color(0xFF155A4F),
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: (isDark ? Colors.white : const Color(0xFF0C312B))
            .withOpacity(0.03),
        hintText: hint,
        hintStyle: GoogleFonts.inter(
          color: isDark ? Colors.white24 : const Color(0x420C312B),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          // Brand green focus ring (was gold).
          borderSide: BorderSide(
            color: isDark ? Colors.white54 : const Color(0xFF155A4F),
            width: 1.5,
          ),
        ),
        errorStyle: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    ).animate().fadeIn(delay: 100.ms);
  }

  /// A closed select box (the chosen label + a chevron) that opens [_pick]
  /// right below itself. [open] gives it the green ring while its menu shows.
  Widget _buildSelectField({
    required String label,
    required bool isDark,
    required bool open,
    required ValueChanged<BuildContext> onTap,
    Color? dot,
  }) {
    final ink = isDark ? Colors.white : const Color(0xFF155A4F);
    return Builder(
      builder: (fieldContext) => Material(
        color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
          0.03,
        ),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => onTap(fieldContext),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: open
                    ? ink
                    : (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.08),
                width: open ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                if (dot != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    style: GoogleFonts.inter(
                      color: ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  color: ink,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The select menu: a cream card that opens directly under the tapped field
  /// (the app's dropdown style — see M4FilterDropdown), one row per choice,
  /// the current one on a soft green row with a check. It is drawn above the
  /// whole page, so the fields below can never cover it.
  Future<void> _pick({
    required BuildContext anchor,
    required String title,
    required List<_TicketChoice> choices,
    required String current,
    required ValueChanged<String> onPicked,
  }) async {
    FocusScope.of(context).unfocus();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const green = Color(0xFF0C312B);
    final ink = isDark ? Colors.white : green;

    final box = anchor.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
    final topLeft = box.localToGlobal(
      Offset(0, box.size.height + 8),
      ancestor: overlay,
    );
    final bottomRight = box.localToGlobal(
      box.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final width = box.size.width < 230 ? 230.0 : box.size.width;

    setState(() => _openPicker = title);
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(topLeft, bottomRight),
        Offset.zero & overlay.size,
      ),
      color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
      surfaceTintColor: Colors.transparent,
      elevation: 14,
      shadowColor: Colors.black.withOpacity(0.25),
      constraints: BoxConstraints(minWidth: width, maxWidth: width),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: ink.withOpacity(0.08)),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 8),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          height: 34,
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
          child: Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
              color: ink.withOpacity(0.5),
            ),
          ),
        ),
        for (final choice in choices)
          PopupMenuItem<String>(
            value: choice.value,
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _choiceRow(
              choice: choice,
              selected: choice.value == current,
              isDark: isDark,
            ),
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openPicker = null);
    if (picked != null) onPicked(picked);
  }

  Widget _choiceRow({
    required _TicketChoice choice,
    required bool selected,
    required bool isDark,
  }) {
    const green = Color(0xFF0C312B);
    final ink = isDark ? Colors.white : green;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: selected ? ink.withOpacity(0.08) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: choice.icon != null
                ? Icon(choice.icon, size: 16, color: ink)
                : Center(
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: choice.dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              choice.label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: ink,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
          ),
          if (selected)
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: isDark ? Colors.white : green,
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.check,
                size: 12,
                color: isDark ? green : const Color(0xFFF4EFE3),
              ),
            ),
        ],
      ),
    );
  }

  /// One file: a ticket carries a single `attachment`. Picking again
  /// replaces it.
  Future<void> _pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );

    final path = result?.paths.whereType<String>().firstOrNull;
    if (path != null) {
      setState(() => _selectedFilePaths = [path]);
    }
  }

  Widget _buildAttachmentSection(bool isDark) {
    return Column(
      children: [
        GestureDetector(
          onTap: _pickFiles,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 40),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.02),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.05),
              ),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : const Color(0xFF0C312B))
                        .withOpacity(0.03),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.paperclip,
                    color: isDark ? Colors.white24 : const Color(0x420C312B),
                    size: 20,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'ADD FILES (PDF, JPG)',
                  style: GoogleFonts.inter(
                    color: isDark ? Colors.white24 : const Color(0x420C312B),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_selectedFilePaths.isNotEmpty) ...[
          const SizedBox(height: 16),
          ..._selectedFilePaths.map((path) {
            final fileName = path.split('/').last;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    fileName.toLowerCase().endsWith('.pdf')
                        ? LucideIcons.fileText
                        : LucideIcons.image,
                    color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                    size: 16,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      fileName,
                      style: GoogleFonts.inter(
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF0C312B),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      LucideIcons.x,
                      color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                      size: 14,
                    ),
                    onPressed: () {
                      setState(() {
                        _selectedFilePaths.remove(path);
                      });
                    },
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSubmitButton(bool isLoading, bool isDark) {
    return Container(
      width: double.infinity,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: isLoading ? null : _submit,
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? Colors.white : const Color(0xFF0C312B),
          foregroundColor: isDark ? Colors.black : const Color(0xFFF4EFE3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: isLoading
            ? SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator.adaptive(
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isDark ? Colors.black : const Color(0xFFF4EFE3),
                  ),
                  strokeWidth: 2,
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
                        'SUBMIT TICKET REQUEST',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          letterSpacing: 0.5,
                        ),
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
    ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.2);
  }
}

/// One choice in the ticket select popups: the value sent to the backend,
/// its label, and an icon (category) or colour dot (priority).
class _TicketChoice {
  const _TicketChoice(this.value, this.label, {this.icon, this.dot});

  final String value;
  final String label;
  final IconData? icon;
  final Color? dot;
}
