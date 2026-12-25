import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pretty_dio_logger/pretty_dio_logger.dart';

class ApiClient {
  final Dio dio;
  final String baseUrl;
  final FlutterSecureStorage storage = const FlutterSecureStorage();

  /// Told when the server answers 401 to a request that carried a token
  /// ("Invalid or expired token"), with the token that was sent. The sign-in
  /// state listens (see AuthNotifier) and sends the user to the login page.
  /// 503s and network errors never reach this: they are not 401s.
  void Function(String sentToken)? onSessionExpired;

  /// Called on a 403 with code `PASSWORD_CHANGE_REQUIRED` to a signed request
  /// (not the sign-in or set-password calls): an investor must set a password
  /// first, and the server refuses everything else until then. Gets the token
  /// that was sent and the server's message.
  void Function(String sentToken, String? message)? onPasswordChangeRequired;

  /// Calls where a 401 means a wrong password or code, not a dead session,
  /// plus the push-device calls made while signing out.
  static final RegExp _signInCall = RegExp(
    r'password|/login|otp|/register|/logout|/api/devices',
  );

  /// True when a 401 on [path], sent with a token, means the session is over.
  static bool isExpiredSession(String path) => !_signInCall.hasMatch(path);

  ApiClient({required this.baseUrl})
    : dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          // Backend can cold-start / respond slowly; 30s was too aggressive and
          // caused "receive timeout" on the projects list. Give it more room.
          connectTimeout: const Duration(seconds: 60),
          receiveTimeout: const Duration(seconds: 90),
          sendTimeout: const Duration(seconds: 60),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // Name the phone in the User-Agent so admin › System Logs can show
          // "Android • M4 App" / "iPhone • M4 App" instead of Dart's default
          // agent. Computed once (device/package lookups are async) and cached.
          final ua = await _userAgent();
          if (ua != null) {
            options.headers['User-Agent'] = ua;
          }

          // Don't overwrite an Authorization header set explicitly on the
          // request. The investor first-login password change uses the token
          // from /investor/login directly, held in memory and deliberately NOT
          // persisted to storage until the investor logs in again.
          if (options.headers['Authorization'] == null) {
            final token = await storage.read(key: 'jwt_token');
            if (token != null) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          return handler.next(options);
        },
        // Note the small copies of every uploaded picture in the reply
        // (`…Variants` fields) before any screen sees it — see
        // image_variants.dart.
        onResponse: (response, handler) {
          recordImageVariants(response.data);
          return handler.next(response);
        },
        onError: (DioException e, handler) {
          if (e.response?.statusCode == 401) {
            final sent = e.requestOptions.headers['Authorization']?.toString();
            if (sent != null &&
                sent.startsWith('Bearer ') &&
                isExpiredSession(e.requestOptions.path)) {
              onSessionExpired?.call(sent.substring(7));
            }
          }
          final body = e.response?.data;
          if (e.response?.statusCode == 403 &&
              body is Map &&
              body['code'] == 'PASSWORD_CHANGE_REQUIRED') {
            final sent = e.requestOptions.headers['Authorization']?.toString();
            if (sent != null &&
                sent.startsWith('Bearer ') &&
                isExpiredSession(e.requestOptions.path)) {
              onPasswordChangeRequired?.call(
                sent.substring(7),
                body['message']?.toString(),
              );
            }
          }
          return handler.next(e);
        },
      ),
    );

    // Minimal logging only. Dumping full request/response bodies (which include
    // base64 image data) flooded logcat with tens of thousands of lines per
    // screen and janked the UI thread (frozen screen on restart). Keep just the
    // request line + errors.
    // Release builds carry no logger at all: the interceptor still walked
    // every request/response (multi-MB catalog payloads included) to decide
    // what to print.
    if (kDebugMode) {
      dio.interceptors.add(
        PrettyDioLogger(
          request: true,
          requestHeader: false,
          requestBody: false,
          responseHeader: false,
          responseBody: false,
          error: true,
          compact: true,
        ),
      );
    }
  }

  // Cached User-Agent — device/package lookups run once for the whole app.
  static String? _cachedUserAgent;
  static Future<String?>? _userAgentFuture;

  static Future<String?> _userAgent() {
    if (_cachedUserAgent != null) return Future.value(_cachedUserAgent);
    return _userAgentFuture ??= _buildUserAgent().then((ua) {
      _cachedUserAgent = ua;
      return ua;
    });
  }

  static Future<String?> _buildUserAgent() async {
    try {
      final app = await PackageInfo.fromPlatform();
      final info = DeviceInfoPlugin();
      String ua;
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        ua =
            'M4FamilyApp/${app.version} (Android ${a.version.release}; '
            '${a.manufacturer} ${a.model})';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        ua =
            'M4FamilyApp/${app.version} (iOS ${i.systemVersion}; '
            '${i.utsname.machine})';
      } else {
        ua = 'M4FamilyApp/${app.version}';
      }
      // Headers must be plain ASCII.
      return ua.replaceAll(RegExp(r'[^\x20-\x7E]'), '');
    } catch (_) {
      // Never let UA construction break a request.
      return null;
    }
  }

  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return dio.get(path, queryParameters: queryParameters);
  }

  Future<Response> post(String path, dynamic data) async {
    return dio.post(path, data: data);
  }

  Future<Response> patch(String path, dynamic data) async {
    return dio.patch(path, data: data);
  }

  Future<Response> delete(String path) async {
    return dio.delete(path);
  }

  // Auth Methods
  Future<Response> sendOtp(String identifier, String role) async {
    return dio.post(
      '/api/auth/send-otp',
      data: {'identifier': identifier, 'role': role},
    );
  }

  Future<Response> verifyOtp(
    String identifier,
    String code,
    String role,
  ) async {
    return dio.post(
      '/api/auth/verify-otp',
      data: {'identifier': identifier, 'token': code, 'role': role},
    );
  }

  /// Password login (web CP: `identifier` = CP ID / phone / email).
  Future<Response> loginWithPassword(String identifier, String password) async {
    return dio.post(
      '/api/auth/login',
      data: {'identifier': identifier, 'password': password},
    );
  }

  /// Registration (web CP signup: `role`: `CP`, plus CP fields).
  Future<Response> register(Map<String, dynamic> body) async {
    return dio.post('/api/auth/register', data: body);
  }

  Future<Response> forgotPassword(String identifier) async {
    return dio.post(
      '/api/auth/forgot-password',
      data: {'identifier': identifier},
    );
  }

  Future<Response> resetPassword({
    required String identifier,
    required String token,
    required String newPassword,
  }) async {
    return dio.post(
      '/api/auth/reset-password',
      data: {
        'identifier': identifier,
        'token': token,
        'newPassword': newPassword,
      },
    );
  }

  Future<Response> getCurrentUser() async {
    return dio.get('/api/auth/me');
  }

  /// Public app config (matches web `GET /api/config` — e.g. support phone/WhatsApp).
  Future<Response> getPublicConfig() async {
    return dio.get('/api/config');
  }

  // ─── Channel Partner (`/api/cp/*`, requireAuth) ─────────────────────────────
  Future<Response> getCpWallet() async {
    return dio.get('/api/cp/wallet');
  }

  Future<Response> getCpReferrals() async {
    return dio.get('/api/cp/referrals');
  }

  Future<Response> createCpReferral(Map<String, dynamic> body) async {
    return dio.post('/api/cp/referrals', data: body);
  }

  Future<Response> patchCpReferralStatus(String id, String status) async {
    return dio.patch('/api/cp/referrals/$id/status', data: {'status': status});
  }

  Future<Response> getCpCommissions() async {
    return dio.get('/api/cp/commissions');
  }

  Future<Response> getCpTracker({Map<String, dynamic>? queryParameters}) async {
    return dio.get('/api/cp/tracker', queryParameters: queryParameters);
  }

  /// Cheap re-check of the tracker while the screen is open: sends the last
  /// ETag as `If-None-Match`, so the server answers an empty **304** when
  /// nothing changed (and a normal 200 with fresh data when it did).
  Future<Response> getCpTrackerIfChanged({
    Map<String, dynamic>? queryParameters,
    String? etag,
  }) async {
    return dio.get(
      '/api/cp/tracker',
      queryParameters: queryParameters,
      options: Options(
        headers: etag != null ? {'If-None-Match': etag} : null,
        validateStatus: (s) => s != null && (s == 200 || s == 304),
      ),
    );
  }

  Future<Response> createCpTracker(Map<String, dynamic> body) async {
    return dio.post('/api/cp/tracker', data: body);
  }

  Future<Response> updateCpTracker(String id, Map<String, dynamic> body) async {
    return dio.patch('/api/cp/tracker/$id', data: body);
  }

  Future<Response> getCpPerformance() async {
    return dio.get('/api/cp/performance');
  }

  /// CP tax / TDS statements (same mock payload as investor tax-reports).
  Future<Response> getCpTaxReports({String? year}) async {
    final q = year != null ? <String, dynamic>{'year': year} : null;
    return dio.get('/api/cp/tax-reports', queryParameters: q);
  }

  /// CP team members (web `GET /api/cp/employees`).
  Future<Response> getCpEmployees() async {
    return dio.get('/api/cp/employees');
  }

  /// Web `POST /api/cp/employees` — body: `{ name, phone, email? }`.
  Future<Response> createCpEmployee(Map<String, dynamic> body) async {
    return dio.post('/api/cp/employees', data: body);
  }

  /// Web `PATCH /api/cp/employees/:id` — body: `{ name, phone, email? }`.
  Future<Response> updateCpEmployee(
    String id,
    Map<String, dynamic> body,
  ) async {
    return dio.patch('/api/cp/employees/$id', data: body);
  }

  /// Web `DELETE /api/cp/employees/:id`.
  Future<Response> deleteCpEmployee(String id) async {
    return dio.delete('/api/cp/employees/$id');
  }

  /// Paginated site visits (web `GET /api/cp/visits`).
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async {
    return dio.get(
      '/api/cp/visits',
      queryParameters: {'page': page, 'limit': limit},
    );
  }

  Future<Response> patchCpVisitStatus(String id, String status) async {
    return dio.patch('/api/cp/visits/$id/status', data: {'status': status});
  }

  /// Create a CP-booked site visit (web `POST /api/cp/visits` — schedule-visit
  /// form: projectId, employeeId, visitDate, clientName, clientPhone, notes).
  Future<Response> createCpVisit(Map<String, dynamic> data) async {
    return dio.post('/api/cp/visits', data: data);
  }

  /// Authenticated leads list (filters: `source`, `status`, etc.).
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async {
    return dio.get('/api/leads', queryParameters: queryParameters);
  }

  /// CP bookings (`GET /api/cp/bookings`).
  Future<Response> getCpBookings() async {
    return dio.get('/api/cp/bookings');
  }

  /// One page of [getCpBookings], in larger pages than its default (the answer
  /// carries `totalPages` for the size used).
  Future<Response> getCpBookingsPage(int page, {int limit = 50}) async {
    return dio.get(
      '/api/cp/bookings',
      queryParameters: {'page': page, 'limit': limit},
    );
  }

  /// Notify Admin about 100% payment settlement (`POST /api/cp/bookings/:id/notify-admin`).
  Future<Response> notifyAdminForSettlement(String bookingId) async {
    return dio.post('/api/cp/bookings/$bookingId/notify-admin', data: {});
  }

  Future<Response> getCatalogContactStaff() async {
    return dio.get('/api/catalog/contact-staff');
  }

  // Catalog Methods
  Future<Response> getProjects() async {
    // Measured: this endpoint sits ~100s in the server before the first byte
    // (one project carries an 8.6 MB base64 heroImage, and Mongo + JSON
    // serialisation of it dominates the request), then streams 9 MB in ~2s.
    // Dio applies `receiveTimeout` to the response HEADERS, so the 90s global
    // limit fired just before every response arrived: the catalog never
    // loaded, never cached, and the Properties screen stayed on fallback
    // projects forever. Nothing blocks on this call — projectsProvider paints
    // cached/fallback data after 8s and swaps the real catalog in when it
    // lands — so the longer limit costs the user no waiting.
    return dio.get(
      '/api/catalog/projects',
      options: Options(receiveTimeout: const Duration(minutes: 4)),
    );
  }

  Future<Response> getProjectDetails(String id) async {
    // Same wall as getProjects(): the heaviest project answers in ~88s, right
    // on top of the 90s global limit, so opening it was a coin toss between
    // the page and a timeout. Every other project answers in ~0.2s.
    return dio.get(
      '/api/catalog/projects/$id',
      options: Options(receiveTimeout: const Duration(minutes: 4)),
    );
  }

  Future<Response> getProjectUpdates(String projectId) async {
    return dio.get(
      '/api/catalog/updates',
      queryParameters: {'project': projectId, 'status': 'Published'},
    );
  }

  Future<Response> getGlobalUpdates() async {
    return dio.get(
      '/api/catalog/updates',
      queryParameters: {'status': 'Published'},
    );
  }

  Future<Response> getProjectProgress(String projectId) async {
    return dio.get('/api/catalog/projects/$projectId/progress');
  }

  Future<Response> getProjectInventory(String projectId) async {
    return dio.get('/api/catalog/projects/$projectId/inventory');
  }

  Future<Response> getLocations() async {
    return dio.get('/api/catalog/locations');
  }

  /// Customization categories/materials. Pass [projectId] to get only that
  /// project's items — without it the server returns every project's options
  /// (a flat must never offer another project's choices).
  Future<Response> getCustomizationOptions({String? projectId}) async {
    return dio.get(
      '/api/catalog/customization-options',
      queryParameters: projectId == null ? null : {'projectId': projectId},
    );
  }

  /// REFINE SEARCH choices ("groups") and each property's location, type
  /// and flats ("projects").
  Future<Response> getProjectFilters() async {
    return dio.get('/api/catalog/project-filters');
  }

  Future<Response> getCommunities() async {
    return dio.get('/api/catalog/communities');
  }

  Future<Response> getCommunityBySlug(String slug) async {
    return dio.get('/api/catalog/communities/$slug');
  }

  Future<Response> getProjectsByCommunity(String communityId) async {
    return dio.get('/api/catalog/projects/community/$communityId');
  }

  // Custom Views Methods
  Future<Response> submitCustomViews(Map<String, dynamic> data) async {
    return dio.post('/api/custom-views', data: data);
  }

  // Web parity: fetch the project/unit-specific config (spaces + options).
  Future<Response> getCustomViewsConfig(String projectId, String config) async {
    return dio.get(
      '/api/custom-views/config',
      queryParameters: {'projectId': projectId, 'config': config},
    );
  }

  Future<Response> getMyCustomViews() async {
    return dio.get('/api/custom-views/my');
  }

  Future<Response> getMyUnits() async {
    return dio.get('/api/customization/my-units');
  }

  /// The customer has used every allowed change of a flat's Custom Views
  /// selections and wants another. The server answers `canChange` (edit may
  /// go ahead) and `told` (M4 Family has been told), with a `message`.
  Future<Response> wantCustomViewChange(String customizationId) async {
    return dio.post('/api/custom-views/$customizationId/want-change', data: {});
  }

  // Lead Generation
  // Lead Generation
  Future<Response> submitLead(Map<String, dynamic> data) async {
    return dio.post('/api/leads', data: data);
  }

  /// Update a lead created earlier — the CP flow registers a customer first
  /// (POST /api/leads) and the follow-up visit form PATCHes that same lead
  /// (interest / visitDate / visitTime / notes) instead of creating a second
  /// one.
  Future<Response> updateLead(String id, Map<String, dynamic> data) async {
    return dio.patch('/api/leads/$id', data: data);
  }

  // Profile Management
  Future<Response> updateMe(Map<String, dynamic> data) async {
    return dio.patch('/api/auth/me', data: data);
  }

  Future<Response> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    return dio.patch(
      '/api/auth/change-password',
      data: {'currentPassword': currentPassword, 'newPassword': newPassword},
    );
  }

  Future<Response> logoutAllSessions() async {
    return dio.post('/api/auth/logout-all');
  }

  Future<Response> deleteMe() async {
    return dio.delete('/api/auth/me');
  }

  Future<Response> uploadAvatar(String filePath) async {
    final fileName = filePath.split('/').last;
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    return dio.post(
      '/api/upload',
      data: formData,
      options: Options(headers: {'Content-Type': 'multipart/form-data'}),
    );
  }

  // Notifications
  Future<Response> getNotifications() async {
    return dio.get('/api/notifications');
  }

  Future<Response> markNotificationAsRead(String id) async {
    return dio.patch('/api/notifications/$id/read');
  }

  Future<Response> markAllNotificationsAsRead() async {
    return dio.patch('/api/notifications/mark-all-read');
  }

  // Push devices (FCM). [authToken] signs a call explicitly — logout uses it
  // because the stored token is being cleared at the same time.
  Future<Response> registerDevice({
    required String token,
    required String platform,
    required String appVersion,
  }) async {
    return dio.post(
      '/api/devices',
      data: {'token': token, 'platform': platform, 'appVersion': appVersion},
    );
  }

  Future<Response> unregisterDevice(String token, {String? authToken}) async {
    return dio.delete(
      '/api/devices',
      data: {'token': token},
      options: authToken == null
          ? null
          : Options(headers: {'Authorization': 'Bearer $authToken'}),
    );
  }

  /// Backend self-test: sends a pop-up to this user's registered phones.
  Future<Response> sendTestPush() async {
    return dio.post('/api/devices/test');
  }

  // System Logs
  Future<Response> getLogs() async {
    return dio.get('/api/logs');
  }

  // Support Tickets
  Future<Response> getTickets() async {
    return dio.get('/api/tickets');
  }

  /// Raise a support ticket. POST /api/tickets reads JSON only (it has no
  /// multipart parser: a multipart body left `req.body` undefined and the
  /// ticket could not be raised). A file goes up first with POST /api/upload
  /// and its `data.fileUrl` is sent as `attachment` (one file).
  Future<Response> createTicket(Map<String, dynamic> data) async {
    return dio.post('/api/tickets', data: data);
  }

  /// Single ticket with its message thread (web `GET /api/tickets/:id`).
  Future<Response> getTicketDetail(String ticketId) async {
    return dio.get('/api/tickets/$ticketId');
  }

  /// Append a message to a ticket (web `POST /api/tickets/:id/messages`).
  Future<Response> postTicketMessage(
    String ticketId, {
    required String text,
    String? attachment,
  }) async {
    return dio.post(
      '/api/tickets/$ticketId/messages',
      data: {'text': text, if (attachment != null) 'attachment': attachment},
    );
  }

  /// Generic file upload (web `POST /api/upload` → `data.fileUrl`).
  Future<Response> uploadFile(String filePath) async {
    final fileName = filePath.split('/').last;
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    return dio.post(
      '/api/upload',
      data: formData,
      options: Options(headers: {'Content-Type': 'multipart/form-data'}),
    );
  }

  // CMS Methods
  Future<Response> getCmsPages() async {
    return dio.get('/api/cms');
  }

  /// One CMS page. With [ifNoneMatch] (the ETag of the copy on screen) the
  /// server answers 304 with no body when the page is unchanged.
  Future<Response> getCmsPage(
    String slug, {
    String portal = 'guest',
    String? ifNoneMatch,
  }) async {
    return dio.get(
      '/api/cms/$slug',
      queryParameters: {'portal': portal},
      options: ifNoneMatch == null
          ? null
          : Options(
              headers: {'If-None-Match': ifNoneMatch},
              validateStatus: (s) => s != null && s < 500,
            ),
    );
  }

  // Content Hub Methods
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async {
    final Map<String, dynamic> params = {
      'type': type,
      'role': role,
      'isPublished': 'true',
    };
    if (projectId != null) params['projectId'] = projectId;
    return dio.get('/api/content', queryParameters: params);
  }

  Future<Response> getContentBySlug(String slug) async {
    return dio.get('/api/content/$slug');
  }

  // System Config
  Future<Response> getSystemConfig() async {
    return dio.get('/api/config');
  }

  Future<Response> updatePreferences(Map<String, dynamic> preferences) async {
    return dio.patch('/api/preferences', data: preferences);
  }

  // Careers Methods
  Future<Response> getJobs() async {
    return dio.get('/api/careers/jobs');
  }

  /// [fullName] goes BEFORE the file (the server reads it first): a name the
  /// phone made up for the CV is then saved as "<Full-Name>-CV.pdf".
  Future<Response> uploadResume(
    String filePath,
    String fileName, {
    String? fullName,
  }) async {
    final name = fullName?.trim() ?? '';
    final formData = FormData.fromMap({
      if (name.isNotEmpty) 'fullName': name,
      'resume': await MultipartFile.fromFile(filePath, filename: fileName),
    });
    return dio.post(
      '/api/careers/upload/resume',
      data: formData,
      options: Options(headers: {'Content-Type': 'multipart/form-data'}),
    );
  }

  Future<Response> applyJob(Map<String, dynamic> data) async {
    return dio.post('/api/careers/apply', data: data);
  }

  // User Preferences & Theme
  Future<Response> updateTheme(String theme) async {
    return dio.patch('/api/user/theme', data: {'theme': theme});
  }

  Future<Response> getMyPreferences() async {
    return dio.get('/api/user/preferences');
  }

  // ─── Investor (`/api/investor/*`) ────────────────────────────────────────────
  /// Web `/investor/login` → `POST /api/investor/login` (identifier = investorId / email / phone).
  Future<Response> investorLogin(String identifier, String password) async {
    return dio.post(
      '/api/investor/login',
      data: {'identifier': identifier, 'password': password},
    );
  }

  /// First-login password set for the investor temporary-key flow.
  /// Spec: POST /api/investor/change-password with `{newPassword}` only and the
  /// token from /investor/login as a Bearer header. That token is held in
  /// memory and never written to storage, so it is passed explicitly here
  /// rather than read from secure storage by the interceptor.
  Future<Response> investorSetPassword({
    required String token,
    required String newPassword,
  }) async {
    return dio.post(
      '/api/investor/change-password',
      data: {'newPassword': newPassword},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Aggregated investor home overview (portfolio, priority project, reports, network).
  Future<Response> getInvestorHubDashboard() async {
    return dio.get('/api/investor/hub/dashboard');
  }

  /// Raw investor portfolio (list of investments).
  Future<Response> getInvestorPortfolio() async {
    return dio.get('/api/investor/portfolio');
  }

  /// Investor stakes in square feet (web `GET /api/investor/holdings`):
  /// each stake carries `squareFeet`; amounts / current value / equity share
  /// are no longer recorded for stakes.
  Future<Response> getInvestorHoldings() async {
    return dio.get('/api/investor/holdings');
  }

  /// Secure investor vault documents (`GET /api/investor/documents`).
  Future<Response> getInvestorDocuments() async {
    return dio.get('/api/investor/documents');
  }

  /// Investor tax / fiscal compliance statements (web `GET /api/investor/tax-reports`).
  Future<Response> getInvestorTaxReports({String? year}) async {
    final q = year != null ? <String, dynamic>{'year': year} : null;
    return dio.get('/api/investor/tax-reports', queryParameters: q);
  }

  // Investor & Referrals
  Future<Response> getInvestorWallet() async {
    return dio.get('/api/investor/wallet');
  }

  Future<Response> getReferralDashboard() async {
    return dio.get('/api/user/referrals/dashboard');
  }

  /// Full referral history — every referral the caller has made, not just the
  /// latest few the dashboard returns. Role-scoped server-side, so the same
  /// endpoint serves the customer and investor portals. Returns rows with
  /// `date/name/phone/project/label/stage/points` plus a `summary`
  /// (`total/booked/rewarded/points`).
  Future<Response> getReferralHistory() async {
    return dio.get('/api/referrals/history');
  }

  /// Create a customer referral. `/api/referral` did not exist (the server
  /// answered "Cannot POST /api/referral"), so every submission failed. The
  /// user referral router is `/api/user/referrals`, matching its /dashboard
  /// and /redeem siblings and the CP/investor create endpoints.
  Future<Response> submitReferral(Map<String, dynamic> data) async {
    return dio.post('/api/user/referrals', data: data);
  }

  /// Old redeem address: it only takes the points off, so the admin never
  /// sees a request. The app now uses [redeemReward]; kept for reference.
  Future<Response> redeemPoints(Map<String, dynamic> data) async {
    return dio.post('/api/user/referrals/redeem', data: data);
  }

  /// Redemption catalog shown on the web's "REDEEM REWARDS" page.
  Future<Response> getRewardsCatalog() async {
    return dio.get('/api/rewards/catalog');
  }

  /// Redeem a catalog reward, as the website does. The server makes a
  /// request the admin approves or rejects (pending until then).
  Future<Response> redeemReward({
    required String rewardId,
    required int points,
  }) async {
    return post('/api/rewards/redeem', {
      'rewardId': rewardId,
      'points': points,
    });
  }

  /// Reward wallet; `availablePoints` is what [redeemReward] checks against.
  Future<Response> getRewardsWallet() async {
    return get('/api/rewards/wallet');
  }

  /// My points history (points earned and used).
  Future<Response> getRewardTransactions() async {
    return get('/api/rewards/transactions');
  }

  /// My redemption requests: the reward, points used, status and the
  /// admin's remarks.
  Future<Response> getRedemptions() async {
    return get('/api/rewards/redemptions');
  }

  // Favourite properties (the heart on a property page)
  /// The signed-in person's favourite properties: `data` = their ids.
  Future<Response> getFavorites() async {
    return dio.get('/api/user/favorites');
  }

  /// Adds [projectId] to the favourites, or removes it when it is one. The
  /// answer's `data` is the new list of ids.
  Future<Response> toggleFavorite(String projectId) async {
    return dio.post('/api/user/favorites', data: {'projectId': projectId});
  }

  // Bookings
  Future<Response> getUserBookings() async {
    return dio.get('/api/user/bookings');
  }

  Future<Response> getMySupportDocuments() async {
    return dio.get('/api/user/documents');
  }

  String resolveUrl(String? url) {
    if (url == null || url.isEmpty) return "";
    if (url.startsWith('http') ||
        url.startsWith('data:') ||
        url.startsWith('tel:') ||
        url.startsWith('mailto:'))
      return url;

    String root = baseUrl;
    if (root.endsWith('/api')) root = root.substring(0, root.length - 4);
    if (root.endsWith('/')) root = root.substring(0, root.length - 1);

    final path = url.startsWith('/') ? url : '/$url';
    return '$root$path';
  }
}
