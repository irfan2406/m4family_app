import 'dart:async';
import 'dart:ui';
import 'package:dio/dio.dart' show Response;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/load_retry.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/live_sync_scope.dart';

/// The CMS page this screen shows (Admin Panel > Pages > Investor Relations).
const kInvestorRelationsSlug = 'investor-relations';

/// Shown when the admin has not set `investor_relations_hero_image` (the
/// website's own fallback).
const kInvestorRelationsFallbackImage =
    'https://images.unsplash.com/photo-1556761175-b413da4baf72?auto=format&fit=crop&q=80';

class InvestorRelationsScreen extends ConsumerStatefulWidget {
  const InvestorRelationsScreen({super.key});

  @override
  ConsumerState<InvestorRelationsScreen> createState() =>
      _InvestorRelationsScreenState();
}

class _InvestorRelationsScreenState
    extends ConsumerState<InvestorRelationsScreen>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isSubmitting = false;
  Map<String, dynamic>? _pageData;
  Map<String, dynamic>? _configData;

  /// Admin edits show while the page is open (as on the web after a reload):
  /// the picture and contact details come from `/api/config`, which the app
  /// already checks every 10s ([listenForAdminChanges]); the page text is
  /// its own CMS page, so this screen checks that itself, the same way
  /// (ETag, so an unchanged page costs a 304 with no body), only while open.
  String? _cmsEtag;
  Timer? _cmsTimer;
  bool _checkingCms = false;
  final LoadRetry _retry = LoadRetry();
  bool _agreedPrivacy = false;
  bool _agreedNews = false;
  bool _prefPhone = false;
  bool _prefEmail = false;

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _messageController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fetchData();
    _startCmsChecks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkCms();
      _startCmsChecks();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // No checks while the app is in the background.
      _cmsTimer?.cancel();
      _cmsTimer = null;
    }
  }

  void _startCmsChecks() {
    _cmsTimer?.cancel();
    _cmsTimer = Timer.periodic(
      LiveSyncScope.checkInterval,
      (_) => _checkCms(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cmsTimer?.cancel();
    _retry.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  /// Loads the page text and the config, each on its own (one failing no
  /// longer loses the other). Keeps what is on screen if a load fails, and
  /// tries again shortly by itself.
  Future<void> _fetchData() async {
    final results = await Future.wait([_fetchCms(), _fetchConfig()]);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (results.contains(false)) {
      _retry.failed(_fetchData);
    } else {
      _retry.succeeded();
    }
  }

  Future<bool> _fetchCms() async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .getCmsPage(kInvestorRelationsSlug);
      _applyCms(res);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _fetchConfig() async {
    try {
      final res = await ref.read(apiClientProvider).getSystemConfig();
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is Map) {
        if (mounted) {
          setState(
            () => _configData = Map<String, dynamic>.from(body['data']),
          );
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyCms(Response res) {
    final body = res.data;
    if (body is Map && body['status'] == true && body['data'] is Map) {
      _cmsEtag = res.headers.value('etag') ?? _cmsEtag;
      if (mounted) {
        setState(() => _pageData = Map<String, dynamic>.from(body['data']));
      }
    }
  }

  /// One cheap check of the page text: 304 when unchanged, the new page when
  /// the admin edited it. A failed check just waits for the next one.
  Future<void> _checkCms() async {
    if (_checkingCms || !mounted) return;
    _checkingCms = true;
    try {
      final res = await ref
          .read(apiClientProvider)
          .getCmsPage(kInvestorRelationsSlug, ifNoneMatch: _cmsEtag);
      if (res.statusCode == 200) _applyCms(res);
    } catch (_) {
      // Offline for now: the next check tries again.
    } finally {
      _checkingCms = false;
    }
  }

  /// Pull to refresh: both, now.
  Future<void> _refresh() async {
    await Future.wait([_fetchCms(), _fetchConfig()]);
  }

  Future<void> _submitInquiry() async {
    if (!_agreedPrivacy) {
      _showToast('Please agree to the Privacy Policy', isError: true);
      return;
    }
    final validationError =
        Validators.nameError(_firstNameController.text, field: 'first name') ??
        Validators.nameError(_lastNameController.text, field: 'last name') ??
        Validators.emailError(_emailController.text) ??
        Validators.phoneError(_phoneController.text);
    if (validationError != null) {
      _showToast(validationError, isError: true);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final apiClient = ref.read(apiClientProvider);
      final response = await apiClient.submitLead({
        'name':
            '${_firstNameController.text.trim()} ${_lastNameController.text.trim()}',
        'email': _emailController.text.trim(),
        'phone': _phoneController.text.trim(),
        'message': _messageController.text.trim(),
        // Server-side enum — 'Investing' isn't valid and was rejected with a
        // 400. Valid: Buying | Selling | Site Visit | Video Call.
        'interest': 'Buying',
        'source': 'online',
        'notes': 'Submitted via Investor Relations Page',
      });

      if (response.data['status'] == true) {
        _showToast('Inquiry Submitted Successfully!');
        _firstNameController.clear();
        _lastNameController.clear();
        _emailController.clear();
        _phoneController.clear();
        _messageController.clear();
        setState(() {
          _agreedPrivacy = false;
          _agreedNews = false;
        });
      } else {
        _showToast(
          response.data['message'] ?? 'Submission failed',
          isError: true,
        );
      }
    } catch (_) {
      _showToast('Submission failed. Please try again.', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 12),
        ),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF163A2C),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Admin edits to the picture or contact details (site config).
    listenForAdminChanges(ref, const {SyncTopic.config}, _fetchConfig);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          'INVESTOR RELATIONS',
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontWeight: FontWeight.bold,
            fontSize: 18,
            letterSpacing: 1,
          ),
        ),
        backgroundColor: isDark
            ? const Color(0xFF0B1026)
            : const Color(0xFFF4EFE3),
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(color: Colors.transparent),
          ),
        ),
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            LucideIcons.arrowLeft,
            color: isDark ? Colors.white70 : const Color(0xFF155A4F),
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      drawer: const ConditionalDrawer(),
      body: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          gradient: isDark
              ? const RadialGradient(
                  center: Alignment.topCenter,
                  radius: 2.5,
                  colors: [Color(0xFF141B3A), Color(0xFF0B1026)],
                )
              : null,
        ),
        child: SafeArea(
          // Edge-to-edge: content runs under the gesture bar so scrolling fills
          // the screen. Trailing padding keeps the last item reachable.
          bottom: false,
          child: _isLoading
              ? Center(
                  child: CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isDark ? Colors.white24 : Colors.black12,
                    ),
                  ),
                )
              : RefreshIndicator.adaptive(
                  onRefresh: _refresh,
                  child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildOverview(),
                      const SizedBox(height: 40),
                      _buildImage(),
                      const SizedBox(height: 48),
                      _buildContactForm(),
                      const SizedBox(height: 48),
                      _buildInvestorContact(),
                      const SizedBox(height: 48),
                    ],
                  ),
                ),
                ),
        ),
      ),
    );
  }

  // ─── CMS Overview ─────────────────────────────────────────
  Widget _buildOverview() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Web parity: the admin can break the title with <br />.
    final rawTitle = (_pageData?['title'] ?? '').toString().trim();
    final title = rawTitle.isEmpty
        ? 'INVESTOR\nRELATIONS'
        : rawTitle.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    final rawContent = (_pageData?['content'] ?? '').toString().trim();
    // No text from the admin: the website's own two paragraphs.
    final content = rawContent.isNotEmpty
        ? rawContent
        : 'At M4 Family Developments, we pride ourselves on building projects '
              'that yield long-term value for both our investors and residents. '
              'The development of a vibrant community is at the heart of our '
              'vision.\n\nTogether, we can shape the future and embark on a '
              'journey towards building sustainable, thriving communities. M4 '
              'Family Developments invites you to explore the endless '
              'possibilities we present.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toString().toUpperCase(),
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontSize: 36,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 28),
        if (content.toString().isNotEmpty)
          ...content
              .toString()
              .split('\n\n')
              .map(
                (paragraph) => Padding(
                  padding: const EdgeInsets.only(bottom: 16, right: 16),
                  child: Text(
                    paragraph,
                    style: GoogleFonts.inter(
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.6),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
      ],
    ).animate().fadeIn().slideY(begin: 0.1);
  }

  /// The picture the admin set (Admin Panel > Settings >
  /// `investor_relations_hero_image`), as the website shows it; the stock
  /// photo only when none is set. The app used to show the stock photo
  /// always, so the admin's picture never appeared.
  String _heroImageUrl() {
    final raw = (_configData?['investor_relations_hero_image'] ?? '')
        .toString()
        .trim();
    if (raw.isEmpty) return kInvestorRelationsFallbackImage;
    final url = ref.read(apiClientProvider).resolveUrl(raw);
    return url.isEmpty
        ? kInvestorRelationsFallbackImage
        : sizedImageUrl(url, ImageSize.large);
  }

  // ─── Hero Image ───────────────────────────────────────────
  Widget _buildImage() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        // 16:9, as on the website (the admin's picture is 1672 x 941).
        aspectRatio: 16 / 9,
        child: CachedNetworkImage(
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          memCacheWidth: 1080,
          imageUrl: _heroImageUrl(),
          fit: BoxFit.cover,
          color: isDark ? Colors.white : null,
          colorBlendMode: isDark ? BlendMode.saturation : null,
          placeholder: (_, __) => Container(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
          errorWidget: (_, __, ___) => Container(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
            child: Center(
              child: Icon(
                LucideIcons.image,
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.24),
                size: 40,
              ),
            ),
          ),
        ),
      ),
    ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.1);
  }

  // ─── Contact / Lead Form ──────────────────────────────────
  Widget _buildContactForm() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'STAY IN TOUCH\nWITH US',
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontSize: 28,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 32),

        // First Name / Last Name Row
        Row(
          children: [
            Expanded(
              child: _buildInputField(
                controller: _firstNameController,
                hint: 'Enter First Name',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildInputField(
                controller: _lastNameController,
                hint: 'Enter Last Name',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildInputField(
          controller: _emailController,
          hint: 'Enter Email Address',
          isEmail: true,
        ),
        const SizedBox(height: 12),
        _buildInputField(
          controller: _phoneController,
          hint: 'Enter Mobile Number',
          isPhone: true,
        ),
        const SizedBox(height: 12),
        _buildMessageField(),
        const SizedBox(height: 28),

        // Preferred Contact Mode
        Text(
          'PREFERRED MODE OF CONTACT:',
          style: GoogleFonts.gelasio(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.54),
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            _buildCheckOption(
              'Phone',
              _prefPhone,
              (v) => setState(() => _prefPhone = v),
            ),
            const SizedBox(width: 32),
            _buildCheckOption(
              'Email',
              _prefEmail,
              (v) => setState(() => _prefEmail = v),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // Checkboxes
        _buildCheckOption(
          "I'd like to hear about news and offers.",
          _agreedNews,
          (v) => setState(() => _agreedNews = v),
        ),
        const SizedBox(height: 12),
        _buildCheckOption(
          "I've read and agree to the Privacy Policy",
          _agreedPrivacy,
          (v) => setState(() => _agreedPrivacy = v),
        ),
        const SizedBox(height: 32),

        // Submit Button
        SizedBox(
          width: double.infinity,
          height: 64,
          child: ElevatedButton(
            onPressed: _isSubmitting ? null : _submitInquiry,
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.white : const Color(0xFF0C312B),
              foregroundColor: isDark ? Colors.black : const Color(0xFFF4EFE3),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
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
                : Text(
                    'SUBMIT',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                    ),
                  ),
          ),
        ),
      ],
    ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.1);
  }

  // ─── Investor Contact Section ─────────────────────────────
  Widget _buildInvestorContact() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // From Admin Panel settings; the website's fallbacks when missing or
    // left empty.
    String setting(String key, String fallback) {
      final v = (_configData?[key] ?? '').toString().trim();
      return v.isEmpty ? fallback : v;
    }

    final contactEmail = setting('contact_email', 'sales@m4group.in');
    final contactPhone = setting('contact_phone', '+91 22 4601 8844');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'INVESTOR CONTACT',
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontSize: 24,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'FOR ANY INVESTOR RELATION RELATED QUESTIONS OR QUERIES PLEASE CONTACT VIA BELOW EMAIL',
          style: GoogleFonts.gelasio(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.72),
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 24),

        // Email Card
        _buildContactCard(
          icon: LucideIcons.mail,
          label: 'Email:',
          value: contactEmail,
          onTap: () => SupportHandlers.launchEmail(contactEmail),
        ),
        const SizedBox(height: 12),

        // Phone Card
        _buildContactCard(
          icon: LucideIcons.phone,
          label: 'Phone:',
          value: contactPhone,
          onTap: () => SupportHandlers.launchCall(contactPhone),
        ),
      ],
    ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.1);
  }

  // ─── Helper Widgets ───────────────────────────────────────
  Widget _buildContactCard({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.04),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.05),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white : const Color(0xFF0C312B),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        style: GoogleFonts.gelasio(
                          color:
                              (isDark ? Colors.white : const Color(0xFF0C312B))
                                  .withOpacity(0.54),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value.toUpperCase(),
                        style: GoogleFonts.inter(
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF155A4F),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hint,
    bool isEmail = false,
    bool isPhone = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextField(
      controller: controller,
      keyboardType: isEmail
          ? TextInputType.emailAddress
          : isPhone
          ? TextInputType.phone
          : TextInputType.name,
      inputFormatters: isEmail
          ? Validators.emailFormatters
          : isPhone
          ? Validators.phoneFormatters
          : Validators.nameFormatters,
      style: GoogleFonts.inter(
        color: isDark ? Colors.white : const Color(0xFF155A4F),
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
            0.72,
          ),
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        filled: true,
        fillColor: (isDark ? Colors.white : const Color(0xFF0C312B))
            .withOpacity(0.04),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 20,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.1),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.1),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageField() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextField(
      controller: _messageController,
      maxLines: 5,
      style: GoogleFonts.inter(
        color: isDark ? Colors.white : const Color(0xFF155A4F),
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        hintText: 'Enter Message',
        hintStyle: GoogleFonts.inter(
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
            0.72,
          ),
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        filled: true,
        fillColor: (isDark ? Colors.white : const Color(0xFF0C312B))
            .withOpacity(0.04),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 20,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.1),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.1),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildCheckOption(
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: value
                  ? (isDark ? Colors.white : const Color(0xFF0C312B))
                  : Colors.transparent,
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.3),
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: value
                ? Icon(
                    LucideIcons.check,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                    size: 14,
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              label,
              style: GoogleFonts.inter(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.6),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
