import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/profile_photo_actions.dart';

class ProfileSettingsScreen extends ConsumerStatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  ConsumerState<ProfileSettingsScreen> createState() =>
      _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends ConsumerState<ProfileSettingsScreen> {
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _dobController;
  late TextEditingController _addressController;
  late TextEditingController _panController;
  late TextEditingController _aadharController;

  bool _pushNotifications = true;
  bool _emailUpdates = true;
  bool _smsAlerts = true;
  bool _isSaving = false;
  bool _isEditing = false;
  bool _isUploadingAvatar = false;
  DateTime? _selectedDob;
  List<Map<String, dynamic>> _familyMembers = [];
  String? _avatarUrl;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  void _loadUserData() {
    final user = ref.read(authProvider).user;
    final ownerDetails = _normalizeOwnerDetails(user?['ownerDetails']);

    _nameController = TextEditingController(
      text:
          user?['fullName'] ??
          '${user?['firstName'] ?? ''} ${user?['lastName'] ?? ''}'.trim(),
    );
    _emailController = TextEditingController(text: user?['email'] ?? '');
    _phoneController = TextEditingController(text: user?['phone'] ?? '');
    _addressController = TextEditingController(text: user?['address'] ?? '');
    _panController = TextEditingController(
      text: (ownerDetails['PAN'] ?? '').toUpperCase(),
    );
    _aadharController = TextEditingController(
      text: ownerDetails['AADHAR'] ?? '',
    );

    if (user?['dob'] != null &&
        user!['dob'].toString().isNotEmpty &&
        !user['dob'].toString().startsWith('0000')) {
      try {
        _selectedDob = DateTime.parse(user['dob']);
        _dobController = TextEditingController(
          text: DateFormat('dd MMM yyyy').format(_selectedDob!).toUpperCase(),
        );
      } catch (e) {
        _dobController = TextEditingController();
      }
    } else {
      _dobController = TextEditingController();
    }

    _pushNotifications = user?['pushNotifications'] ?? true;
    _emailUpdates = user?['emailUpdates'] ?? true;
    _smsAlerts = user?['smsAlerts'] ?? true;
    _avatarUrl = user?['avatarUrl'];

    _familyMembers = List<Map<String, dynamic>>.from(
      user?['familyMembers'] ?? user?['familyDetails'] ?? [],
    );
  }

  Map<String, String> _normalizeOwnerDetails(dynamic raw) {
    if (raw == null || raw is! Map) return {'PAN': '', 'AADHAR': ''};
    final map = Map<String, dynamic>.from(raw);
    return {
      'PAN': map['PAN']?.toString() ?? map['pan']?.toString() ?? '',
      'AADHAR':
          map['AADHAR']?.toString() ??
          map['aadhaar']?.toString() ??
          map['aadhar']?.toString() ??
          '',
    };
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _dobController.dispose();
    _addressController.dispose();
    _panController.dispose();
    _aadharController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    if (!_isEditing) return;
    // The M4 wheel chooser every other portal's Date of Birth already uses.
    // This screen had its own CupertinoDatePicker sheet — a different wheel,
    // a "SELECT BIRTHDAY" header and a gold DONE that committed on scroll
    // instead of CANCEL / CONFIRM.
    // The one M4 chooser, same as every booking sheet: starts on today and
    // runs forward.
    final now = DateTime.now();
    final picked = await showM4DateTimeSheet(
      context,
      initial: _selectedDob ?? DateTime(2000),
      minDate: DateTime(now.year, now.month, now.day),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDob = picked;
      _dobController.text = DateFormat(
        'dd MMM yyyy',
      ).format(picked).toUpperCase();
    });
  }

  Future<void> _handleSave() async {
    final vErr =
        Validators.nameError(_nameController.text, field: 'full name') ??
        Validators.emailError(_emailController.text) ??
        Validators.phoneError(_phoneController.text);
    if (vErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(vErr), backgroundColor: Colors.red.shade700),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      final nameParts = _nameController.text.trim().split(" ");
      final firstName = nameParts[0];
      final lastName = nameParts.length > 1
          ? nameParts.sublist(1).join(" ")
          : "";

      final user = ref.read(authProvider).user;
      final existingOwnerDetails = user?['ownerDetails'] is Map
          ? Map<String, dynamic>.from(user!['ownerDetails'])
          : <String, dynamic>{};

      final updateData = {
        'firstName': firstName,
        'lastName': lastName,
        'email': _emailController.text,
        'phone': _phoneController.text,
        'address': _addressController.text,
        'dob': _selectedDob?.toIso8601String(),
        'familyDetails': _familyMembers,
        'familyMembers': _familyMembers,
        'ownerDetails': {
          ...existingOwnerDetails,
          'PAN': _panController.text,
          'AADHAR': _aadharController.text,
        },
        'pushNotifications': _pushNotifications,
        'emailUpdates': _emailUpdates,
        'smsAlerts': _smsAlerts,
      };

      final res = await ref.read(apiClientProvider).updateMe(updateData);
      if (res.data['status'] == true) {
        await ref.read(authProvider.notifier).fetchMe();
        setState(() => _isEditing = false);
      }
    } catch (e) {
      // Handle error
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// The camera button: with a photo, a choice of CHANGE PHOTO or REMOVE
  /// PHOTO (see profile_photo_actions.dart); without one, the gallery.
  Future<void> _onPhotoButton() async {
    final choice = await chooseProfilePhotoAction(
      context,
      hasPhoto: hasProfilePhoto(_avatarUrl),
    );
    if (!mounted || choice == null) return;
    if (choice == ProfilePhotoChoice.change) return _pickAndUploadAvatar();
    if (!await confirmRemoveProfilePhoto(context) || !mounted) return;
    setState(() => _isUploadingAvatar = true);
    final error = await removeProfilePhoto(context);
    if (!mounted) return;
    setState(() {
      _isUploadingAvatar = false;
      if (error == null) _avatarUrl = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: error == null
            ? const Color(0xFF163A2C)
            : const Color(0xFFC65B46),
        content: Text(error ?? kProfilePhotoRemoved),
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );

    if (image == null) return;

    setState(() => _isUploadingAvatar = true);
    try {
      final res = await ref.read(apiClientProvider).uploadAvatar(image.path);
      if (res.data['status'] == true && res.data['data'] != null) {
        final newUrl = res.data['data']['fileUrl'];
        // Update user profile with new avatar URL
        await ref.read(apiClientProvider).updateMe({'avatarUrl': newUrl});
        await ref.read(authProvider.notifier).fetchMe();
        setState(() => _avatarUrl = newUrl);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFC65B46),
            content: Text('Failed to upload profile picture'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF141B3A)
          : const Color(0xFFF4EFE3),
      extendBody: true,
      bottomNavigationBar: NavigationPill(
        currentIndex: -1,
        onTap: (i) {
          ref.read(navigationProvider.notifier).state = i;
          Navigator.of(context).popUntil((r) => r.isFirst);
        },
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(isDark),
            if (_isSaving)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: isDark ? Colors.white24 : Colors.black26,
              ),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildAvatarSection(isDark),
                    const SizedBox(height: 32),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 16),
                      child: Text(
                        'ACCOUNT DETAILS',
                        style: GoogleFonts.gelasio(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? Colors.white38
                              : const Color(0xFF155A4F),
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    // Web parity: ALL fields inside ONE card with a single shadow.
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF141B3A)
                            : const Color(0xFFF4EFE3),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color:
                              (isDark ? Colors.white : const Color(0xFF0C312B))
                                  .withOpacity(0.05),
                        ),
                        boxShadow: isDark
                            ? []
                            : [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.06),
                                  blurRadius: 30,
                                  offset: const Offset(0, 15),
                                ),
                              ],
                      ),
                      child: Column(
                        children: [
                          _buildField(
                            "FULL NAME",
                            _nameController,
                            isDark,
                            enabled: _isEditing,
                            keyboardType: TextInputType.name,
                            inputFormatters: Validators.nameFormatters,
                          ),
                          const SizedBox(height: 20),
                          _buildField(
                            "EMAIL ADDRESS",
                            _emailController,
                            isDark,
                            enabled: _isEditing,
                            keyboardType: TextInputType.emailAddress,
                            inputFormatters: Validators.emailFormatters,
                          ),
                          const SizedBox(height: 20),
                          _buildField(
                            "PHONE NUMBER",
                            _phoneController,
                            isDark,
                            enabled: _isEditing,
                            keyboardType: TextInputType.phone,
                            inputFormatters: Validators.phoneFormatters,
                          ),
                          const SizedBox(height: 20),
                          _buildDateField(
                            "DATE OF BIRTH",
                            _dobController,
                            isDark,
                          ),
                          const SizedBox(height: 20),
                          _buildField(
                            "CURRENT ADDRESS",
                            _addressController,
                            isDark,
                            enabled: _isEditing,
                          ),
                          const SizedBox(height: 20),
                          _buildField(
                            "PAN",
                            _panController,
                            isDark,
                            enabled: _isEditing,
                            capitalization: TextCapitalization.characters,
                          ),
                          const SizedBox(height: 20),
                          _buildField(
                            "AADHAAR",
                            _aadharController,
                            isDark,
                            enabled: _isEditing,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 40),
                    _buildNotificationPreferences(isDark),
                    const SizedBox(height: 32),
                    _buildAccountManagement(isDark),
                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Web parity: a profile header CARD — avatar (with dark camera badge),
  // the name, and the email, all centered in a white rounded card.
  Widget _buildAvatarSection(bool isDark) {
    final apiClient = ref.read(apiClientProvider);
    final String name = _nameController.text;
    final String email = _emailController.text;
    final String initial = name.isNotEmpty ? name[0].toUpperCase() : "U";

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
            0.05,
          ),
        ),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 30,
                  offset: const Offset(0, 15),
                ),
              ],
      ),
      child: Column(
        children: [
          Stack(
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: (isDark ? Colors.white : const Color(0xFF0C312B))
                        .withOpacity(0.1),
                    width: 2,
                  ),
                  boxShadow: isDark
                      ? []
                      : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.1),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                ),
                child: ClipOval(
                  child: _isUploadingAvatar
                      ? Container(
                          color: isDark
                              ? Colors.white10
                              : const Color(0xFF163A2C).withOpacity(0.05),
                          child: const Center(
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2,
                            ),
                          ),
                        )
                      : hasProfilePhoto(_avatarUrl)
                      ? CachedNetworkImage(
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          memCacheWidth: 1080,
                          // The avatar's small copy (image_variants.dart).
                          imageUrl: sizedImageUrl(
                            apiClient.resolveUrl(_avatarUrl),
                            ImageSize.thumb,
                          ),
                          fit: BoxFit.cover,
                          placeholder: (context, url) => Container(
                            color: isDark
                                ? Colors.white10
                                : const Color(0xFF163A2C).withOpacity(0.05),
                            child: const Center(
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) =>
                              _buildAvatarPlaceholder(isDark, initial),
                        )
                      : _buildAvatarPlaceholder(isDark, initial),
                ),
              ),
              if (!_isUploadingAvatar)
                Positioned(
                  bottom: 0,
                  right: 0,
                  // A 48dp tap area round the 38dp camera badge.
                  child: MinTapArea(
                    label: hasProfilePhoto(_avatarUrl)
                        ? 'Change or remove photo'
                        : 'Change photo',
                    onTap: _onPhotoButton,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        // Web parity: bg-primary (dark) badge, not blue.
                        color: isDark ? Colors.white : const Color(0xFF0C312B),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF141B3A)
                              : const Color(0xFFF4EFE3),
                          width: 3,
                        ),
                      ),
                      child: Icon(
                        LucideIcons.camera,
                        color: isDark
                            ? const Color(0xFF0C312B)
                            : const Color(0xFFF4EFE3),
                        size: 16,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            name.toUpperCase(),
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF0C312B),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            email.toUpperCase(),
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white38 : const Color(0x730C312B),
              letterSpacing: 2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarPlaceholder(bool isDark, String initial) {
    return Container(
      color: isDark
          ? Colors.white10
          : const Color(0xFF163A2C).withOpacity(0.05),
      child: Center(
        child: Text(
          initial,
          style: GoogleFonts.gelasio(
            textStyle: const TextStyle(inherit: true),
            fontSize: 32,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white38 : const Color(0xFF155A4F),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        children: [
          _IconButton(
            icon: LucideIcons.chevronLeft,
            isDark: isDark,
            onTap: () => Navigator.pop(context),
          ),
          Expanded(
            child: Center(
              child: Text(
                'SETTINGS',
                style: GoogleFonts.gelasio(
                  textStyle: const TextStyle(inherit: true),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF0C312B),
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
          if (!_isEditing)
            _IconButton(
              icon: LucideIcons.edit2,
              isDark: isDark,
              onTap: () => setState(() => _isEditing = true),
            )
          else
            // Web parity: black pill with a save (disk) icon + "SAVE".
            TextButton.icon(
              onPressed: _handleSave,
              icon: Icon(
                LucideIcons.save,
                size: 14,
                color: isDark
                    ? const Color(0xFF0C312B)
                    : const Color(0xFFF4EFE3),
              ),
              style: TextButton.styleFrom(
                backgroundColor: isDark
                    ? Colors.white
                    : const Color(0xFF0C312B),
                foregroundColor: isDark
                    ? Colors.black
                    : const Color(0xFFF4EFE3),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              label: Text(
                'SAVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController controller,
    bool isDark, {
    bool enabled = true,
    TextCapitalization capitalization = TextCapitalization.none,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(inherit: true),
              fontSize: 8,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white38 : const Color(0xFF155A4F),
              letterSpacing: 1,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            // Flat inset input — the single shadow lives on the outer card.
            color: isDark
                ? Colors.white.withOpacity(0.03)
                : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.06),
            ),
          ),
          child: TextField(
            controller: controller,
            enabled: enabled,
            textCapitalization: capitalization,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(inherit: true),
              fontSize: 15,
              fontWeight: FontWeight.w500,
              // Keep values dark/readable even when not editing.
              color: enabled
                  ? (isDark ? Colors.white : const Color(0xFF0C312B))
                  : (isDark ? Colors.white70 : const Color(0xFF0C312B)),
            ),
            decoration: const InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDateField(
    String label,
    TextEditingController controller,
    bool isDark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(inherit: true),
              fontSize: 8,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white38 : const Color(0xFF155A4F),
              letterSpacing: 1,
            ),
          ),
        ),
        GestureDetector(
          onTap: _selectDate,
          child: Container(
            decoration: BoxDecoration(
              // Flat inset input — the single shadow lives on the outer card.
              color: isDark
                  ? Colors.white.withOpacity(0.03)
                  : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.06),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Text(
                      controller.text.isEmpty ? "SELECT DATE" : controller.text,
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(inherit: true),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: _isEditing
                            ? (isDark ? Colors.white : const Color(0xFF0C312B))
                            : (isDark
                                  ? Colors.white70
                                  : const Color(0xFF0C312B)),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: Icon(
                    LucideIcons.calendar,
                    color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNotificationPreferences(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "NOTIFICATION PREFERENCES",
          style: GoogleFonts.gelasio(
            textStyle: const TextStyle(inherit: true),
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white38 : const Color(0xFF155A4F),
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        // Web parity: all three toggles inside ONE card.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.05),
            ),
            boxShadow: isDark
                ? []
                : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 30,
                      offset: const Offset(0, 15),
                    ),
                  ],
          ),
          child: Column(
            children: [
              _buildToggleTile(
                "PUSH NOTIFICATIONS",
                "RECEIVE ALERTS ON YOUR DEVICE",
                _pushNotifications,
                isDark,
                (val) => setState(() => _pushNotifications = val),
              ),
              _buildToggleTile(
                "EMAIL UPDATES",
                "PROPERTY NEWS AND OFFERS",
                _emailUpdates,
                isDark,
                (val) => setState(() => _emailUpdates = val),
              ),
              _buildToggleTile(
                "SMS ALERTS",
                "PAYMENT AND BOOKING UPDATES",
                _smsAlerts,
                isDark,
                (val) => setState(() => _smsAlerts = val),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToggleTile(
    String title,
    String subtitle,
    bool value,
    bool isDark,
    Function(bool) onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.white : const Color(0xFF155A4F),
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: _isEditing ? onChanged : null,
            activeColor: isDark ? Colors.white : const Color(0xFF0C312B),
            activeTrackColor: isDark ? Colors.white24 : Colors.black12,
          ),
        ],
      ),
    );
  }

  // The last action on the page, and the only destructive one, so it is
  // picked out rather than left as flat text: a soft red wash, a hairline of
  // the same red and a low lift under it. Pressing (or hovering, on a desktop
  // build) deepens the wash instead of flashing a grey ripple.
  Widget _buildAccountManagement(bool isDark) {
    const danger = Color(0xFFC65B46);
    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: danger.withOpacity(0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: danger.withOpacity(0.22)),
          boxShadow: [
            BoxShadow(
              color: danger.withOpacity(isDark ? 0.10 : 0.16),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: TextButton(
          onPressed: () => GoRouter.of(context).push('/profile/deactivate'),
          style:
              TextButton.styleFrom(
                foregroundColor: danger,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ).copyWith(
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.pressed)) {
                    return danger.withOpacity(0.22);
                  }
                  if (states.contains(WidgetState.hovered)) {
                    return danger.withOpacity(0.14);
                  }
                  return null;
                }),
              ),
          child: Text(
            'DEACTIVATE ACCOUNT',
            style: GoogleFonts.gelasio(
              textStyle: const TextStyle(inherit: true),
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;
  const _IconButton({
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
        ),
        child: Icon(
          icon,
          color: isDark ? Colors.white54 : const Color(0xFF155A4F),
          size: 20,
        ),
      ),
    );
  }
}
