import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final apiClientProvider = Provider(
  (ref) => ApiClient(
    baseUrl: dotenv.get(
      'API_URL',
      // Production backend (same host the web uses). The old 10.0.2.2 fallback
      // only works inside an emulator and breaks images/data on real devices.
      fallback: 'https://api.mym4family.com',
    ),
  ),
);

enum AuthStatus { initial, loading, otpSent, authenticated, error }

class AuthState {
  final AuthStatus status;
  final String? error;
  final String? identifier;
  final String? devOtp;
  final String? role;
  final Map<String, dynamic>? user;
  // True once the initial stored-token check has completed (prevents the
  // guest-shell flash on cold start while resolving the session).
  final bool bootstrapped;
  // True when the investor signed in with a temporary key and must set a new
  // password before using the portal (login routes to Set New Password).
  final bool mustChangePassword;
  // The /investor/login token for the first-login flow, held IN MEMORY ONLY and
  // never written to storage (spec rule 02: no session is saved while a
  // password change is required). Used only to call investorSetPassword.
  final String? firstLoginToken;

  AuthState({
    this.status = AuthStatus.initial,
    this.error,
    this.identifier,
    this.devOtp,
    this.role,
    this.user,
    this.bootstrapped = false,
    this.mustChangePassword = false,
    this.firstLoginToken,
  });

  AuthState copyWith({
    AuthStatus? status,
    String? error,
    String? identifier,
    String? devOtp,
    String? role,
    Map<String, dynamic>? user,
    bool? bootstrapped,
    bool? mustChangePassword,
    String? firstLoginToken,
    bool clearFirstLoginToken = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      error: error ?? this.error,
      identifier: identifier ?? this.identifier,
      devOtp: devOtp ?? this.devOtp,
      role: role ?? this.role,
      user: user ?? this.user,
      bootstrapped: bootstrapped ?? this.bootstrapped,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      firstLoginToken: clearFirstLoginToken
          ? null
          : (firstLoginToken ?? this.firstLoginToken),
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final ApiClient _apiClient;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  AuthNotifier(this._apiClient) : super(AuthState()) {
    _apiClient.onSessionExpired = _sessionExpired;
    _apiClient.onPasswordChangeRequired = _passwordChangeRequired;
    _checkToken();
  }

  final StreamController<String> _expired = StreamController.broadcast();
  bool _expiring = false;

  /// The role (cp, investor, customer...) of a session the server ended while
  /// the app was open. SessionExpiredScope opens that portal's login page.
  Stream<String> get sessionExpired => _expired.stream;

  /// Why the last session ended, when it was not simply an expired sign-in
  /// (SessionExpiredScope shows it once).
  String? _endMessage;

  /// The message for the session that just ended, once; null for a plain
  /// expired sign-in.
  String? takeEndMessage() {
    final message = _endMessage;
    _endMessage = null;
    return message;
  }

  /// A 403 `PASSWORD_CHANGE_REQUIRED` to a saved session: the investor must
  /// set a password first (an admin gave a temporary key). Signing in again
  /// with that key opens the set-password page, so the session ends as for a
  /// 401, with the server's words.
  Future<void> _passwordChangeRequired(String sentToken, String? message) {
    final text = message?.trim() ?? '';
    return _sessionExpired(
      sentToken,
      message: text.isNotEmpty
          ? text
          : 'Please set a new password first. Sign in with the temporary '
                'key from M4 Family.',
    );
  }

  /// The server said 401 to a signed request. Only the token still saved on
  /// the phone counts: a late answer to an older sign-in changes nothing.
  Future<void> _sessionExpired(String sentToken, {String? message}) async {
    if (!mounted || _expiring || state.status != AuthStatus.authenticated) {
      return;
    }
    final saved = await _storage.read(key: 'jwt_token');
    if (saved == null || saved != sentToken) return;
    if (!mounted || _expiring || state.status != AuthStatus.authenticated) {
      return;
    }
    _expiring = true;
    final role = (state.user?['role'] ?? state.role ?? '')
        .toString()
        .toLowerCase();
    state = AuthState(status: AuthStatus.initial, bootstrapped: true);
    _endMessage = message;
    if (!_expired.isClosed) _expired.add(role);
    try {
      await _forgetSession();
    } finally {
      _expiring = false;
    }
  }

  @override
  void dispose() {
    if (_apiClient.onSessionExpired == _sessionExpired) {
      _apiClient.onSessionExpired = null;
    }
    if (_apiClient.onPasswordChangeRequired == _passwordChangeRequired) {
      _apiClient.onPasswordChangeRequired = null;
    }
    _expired.close();
    super.dispose();
  }

  Future<void> _checkToken() async {
    final token = await _storage.read(key: 'jwt_token');
    if (token != null) {
      await fetchMe();
    }
    if (mounted) state = state.copyWith(bootstrapped: true);
  }

  /// A response body only counts as an account if it actually identifies
  /// one. A 200 with an unexpected shape used to be stored as the user, which
  /// left the role null — and a null role lands in the customer portal.
  static Map<String, dynamic>? _asUserMap(dynamic raw) {
    Map<String, dynamic>? m;
    if (raw is Map<String, dynamic>) {
      m = raw;
    } else if (raw is Map) {
      m = Map<String, dynamic>.from(raw);
    }
    if (m == null) return null;
    final hasId = (m['_id'] ?? m['id'])?.toString().isNotEmpty ?? false;
    final hasRole = m['role']?.toString().isNotEmpty ?? false;
    return (hasId || hasRole) ? m : null;
  }

  /// Applies an already-known user payload (e.g. the body a PATCH /me returns)
  /// so the UI reflects a save immediately, without waiting on [fetchMe].
  void setUser(Map<String, dynamic> user) {
    if (!mounted) return;
    state = state.copyWith(status: AuthStatus.authenticated, user: user);
  }

  Future<void> fetchMe() async {
    try {
      final response = await _apiClient.getCurrentUser();
      if (response.statusCode == 200 || response.statusCode == 201) {
        final user = _asUserMap(response.data['data'] ?? response.data);
        if (user == null) {
          // Signing in with no resolvable account means a null role, and a
          // null role silently means "customer". Fall back to the cached
          // profile instead of guessing the portal.
          await _restoreCachedUser();
          return;
        }
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: user,
          role: user['role']?.toString(),
        );
        // Cache the profile so a later network blip cannot cost the session.
        unawaited(_cacheUser(user));
      }
    } on DioException catch (e) {
      // A 401 means the token really is dead - stay unauthenticated so the
      // user signs in again. Anything else (timeout, no connection, 5xx) must
      // NOT sign them out: restore the cached profile, otherwise the app falls
      // through to the guest shell and looks like a spontaneous logout.
      if (e.response?.statusCode == 401) return;
      await _restoreCachedUser();
    } catch (_) {
      await _restoreCachedUser();
    }
  }

  /// Saves [user] for [_restoreCachedUser]. Every sign-in does this, so the
  /// account that used this phone before can never come back in its place; a
  /// body that identifies no account removes the saved one instead.
  Future<void> _cacheUser(Map<String, dynamic>? user) async {
    final account = _asUserMap(user);
    try {
      if (account != null) {
        await _storage.write(key: 'cached_user', value: jsonEncode(account));
        return;
      }
    } catch (_) {
      // Not saved: whoever was saved before must go all the same.
    }
    try {
      await _storage.delete(key: 'cached_user');
    } catch (_) {}
  }

  /// Re-authenticates from the cached profile when the network is unavailable
  /// but a token is still stored.
  Future<void> _restoreCachedUser() async {
    if (!mounted || state.status == AuthStatus.authenticated) return;
    try {
      final token = await _storage.read(key: 'jwt_token');
      if (token == null) return;
      final raw = await _storage.read(key: 'cached_user');
      if (raw == null) return;
      final user = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      state = state.copyWith(status: AuthStatus.authenticated, user: user);
    } catch (_) {
      // Cache unreadable - leave the state alone rather than guess.
    }
  }

  Future<void> sendOtp(String identifier, String role) async {
    state = state.copyWith(status: AuthStatus.loading);
    try {
      final response = await _apiClient.sendOtp(identifier, role);
      if (response.statusCode == 200 || response.statusCode == 201) {
        final devOtp = response.data['data'] != null
            ? response.data['data']['devOtp']?.toString()
            : null;
        state = state.copyWith(
          status: AuthStatus.otpSent,
          identifier: identifier,
          devOtp: devOtp,
          role: role,
        );
      } else {
        state = state.copyWith(
          status: AuthStatus.error,
          error: 'Failed to send OTP',
        );
      }
    } catch (e) {
      // Was e.toString(), which dumped the raw DioException at the user.
      state = state.copyWith(
        status: AuthStatus.error,
        error: friendlyApiError(
          e,
          fallback:
              'Could not send the code. Please check the number and try again.',
        ),
      );
    }
  }

  /// Web `/auth/cp/login`: password + CP ID; rejects non-CP roles like the web client.
  Future<String?> loginCpWithPassword(
    String identifier,
    String password,
  ) async {
    state = state.copyWith(status: AuthStatus.loading, error: null);
    // Set once this attempt has saved a token, so a failure after that point
    // (e.g. /me) removes it — otherwise the "failed" login silently came back
    // on the next app start.
    var tokenSaved = false;
    try {
      final response = await _apiClient.loginWithPassword(
        identifier.trim(),
        password,
      );
      final ok = response.statusCode == 200 && response.data['status'] == true;
      if (!ok) {
        final msg = response.data['message']?.toString() ?? 'Login failed';
        state = state.copyWith(status: AuthStatus.initial, error: null);
        return msg;
      }
      final data = response.data['data'];
      final role = data['user']?['role']?.toString().toLowerCase();
      if (role != 'cp') {
        state = state.copyWith(status: AuthStatus.initial, error: null);
        return 'Access denied. Channel Partner account required under this ID.';
      }
      final token = data['accessToken'] as String;
      await _storage.write(key: 'jwt_token', value: token);
      tokenSaved = true;
      final userResponse = await _apiClient.getCurrentUser();
      final raw = userResponse.data['data'] ?? userResponse.data;
      Map<String, dynamic>? userMap;
      if (raw is Map<String, dynamic>) {
        userMap = raw;
      } else if (raw is Map) {
        userMap = Map<String, dynamic>.from(raw);
      }
      await _cacheUser(userMap);
      state = state.copyWith(status: AuthStatus.authenticated, user: userMap);
      return null;
    } on DioException catch (e) {
      if (tokenSaved) await _storage.delete(key: 'jwt_token');
      state = state.copyWith(status: AuthStatus.initial, error: null);
      // The server's own reason when it gives one, else a plain sentence —
      // never Dio's raw dump.
      return friendlyApiError(e, fallback: 'Login failed. Please try again.');
    } catch (e) {
      if (tokenSaved) await _storage.delete(key: 'jwt_token');
      state = state.copyWith(status: AuthStatus.initial, error: null);
      return 'Login failed. Please try again.';
    }
  }

  /// Web `/investor/login`: identifier (investorId / email / phone) + password; rejects non-investor roles.
  Future<String?> loginInvestorWithPassword(
    String identifier,
    String password,
  ) async {
    state = state.copyWith(status: AuthStatus.loading, error: null);
    // See loginCpWithPassword: a token saved by this attempt is removed again
    // if the attempt fails afterwards.
    var tokenSaved = false;
    try {
      final response = await _apiClient.investorLogin(
        identifier.trim(),
        password,
      );
      final ok = response.statusCode == 200 && response.data['status'] == true;
      if (!ok) {
        final msg = response.data['message']?.toString() ?? 'Login failed';
        state = state.copyWith(status: AuthStatus.initial, error: null);
        return msg;
      }
      final data = response.data['data'];
      final role = data['user']?['role']?.toString().toLowerCase();
      if (role != 'investor') {
        state = state.copyWith(status: AuthStatus.initial, error: null);
        return 'Access denied. This portal is reserved for premium investors.';
      }
      // Investor login returns `token` (CP returns `accessToken`).
      final token = (data['token'] ?? data['accessToken'])?.toString();
      if (token == null || token.isEmpty) {
        state = state.copyWith(status: AuthStatus.initial, error: null);
        return 'Login failed: missing session token.';
      }

      // Spec: when the backend returns `data.user.firstLoginRequired: true`, a
      // temporary key was used and a new password must be set first. Do NOT
      // save the session or enter the portal — hold the token in memory so the
      // Set New Password screen can call the API, and route there instead.
      if (_isFirstLoginRequired(data)) {
        state = state.copyWith(
          status: AuthStatus.initial,
          error: null,
          mustChangePassword: true,
          firstLoginToken: token,
        );
        return null;
      }

      await _storage.write(key: 'jwt_token', value: token);
      tokenSaved = true;
      final userResponse = await _apiClient.getCurrentUser();
      final raw = userResponse.data['data'] ?? userResponse.data;
      Map<String, dynamic>? userMap;
      if (raw is Map<String, dynamic>) {
        userMap = raw;
      } else if (raw is Map) {
        userMap = Map<String, dynamic>.from(raw);
      }
      await _cacheUser(userMap);
      state = state.copyWith(
        status: AuthStatus.authenticated,
        user: userMap,
        mustChangePassword: false,
        clearFirstLoginToken: true,
      );
      return null;
    } on DioException catch (e) {
      if (tokenSaved) await _storage.delete(key: 'jwt_token');
      state = state.copyWith(status: AuthStatus.initial, error: null);
      return friendlyApiError(e, fallback: 'Login failed. Please try again.');
    } catch (e) {
      if (tokenSaved) await _storage.delete(key: 'jwt_token');
      state = state.copyWith(status: AuthStatus.initial, error: null);
      return 'Login failed. Please try again.';
    }
  }

  /// Reads the backend's first-login signal: `data.user.firstLoginRequired`
  /// (spec). Accepts true, 1, "true", "1". Falls back to a top-level key if the
  /// server ever moves it.
  static bool _isFirstLoginRequired(dynamic data) {
    if (data is! Map) return false;
    final user = data['user'];
    dynamic v = (user is Map) ? user['firstLoginRequired'] : null;
    v ??= data['firstLoginRequired'];
    return v == true ||
        v == 1 ||
        (v is String && (v.toLowerCase() == 'true' || v == '1'));
  }

  /// Sets the new password in the investor first-login flow using the in-memory
  /// token (spec: POST /api/investor/change-password {newPassword}). On success
  /// the token is discarded — the investor then logs in again with the new
  /// password. Returns an error message, or null on success.
  Future<String?> completeFirstLoginPassword(String newPassword) async {
    final token = state.firstLoginToken;
    if (token == null || token.isEmpty) {
      return 'Your session expired. Please log in again.';
    }
    try {
      final res = await _apiClient.investorSetPassword(
        token: token,
        newPassword: newPassword,
      );
      // Any 2xx with the server's status:true is a success (a 201 used to be
      // shown as a failure after the password had already changed).
      final code = res.statusCode ?? 0;
      final ok =
          code >= 200 &&
          code < 300 &&
          (res.data is Map && res.data['status'] == true);
      if (!ok) {
        final msg = res.data is Map
            ? (res.data as Map)['message']?.toString()
            : null;
        return msg ?? 'Failed to update password';
      }
      state = state.copyWith(
        mustChangePassword: false,
        clearFirstLoginToken: true,
      );
      return null;
    } on DioException catch (e) {
      return friendlyApiError(e, fallback: 'Failed to update password');
    } catch (_) {
      return 'Failed to update password';
    }
  }

  /// Abandons the first-login flow (back / cancel): drops the in-memory token
  /// and flag so the portal stays unreachable and the investor returns to Login.
  void cancelFirstLogin() {
    state = state.copyWith(
      mustChangePassword: false,
      clearFirstLoginToken: true,
    );
  }

  Future<void> verifyOtp(String code) async {
    if (state.identifier == null) return;
    state = state.copyWith(status: AuthStatus.loading);
    // A token saved by this attempt is removed again if the attempt fails
    // afterwards (e.g. /me errors), so the next cold start can't restore a
    // sign-in the user was told failed.
    var tokenSaved = false;
    try {
      final response = await _apiClient.verifyOtp(
        state.identifier!,
        code,
        state.role ?? 'CUSTOMER',
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        // Null-safe: a 200 with an unexpected shape used to throw here and then
        // surface as another raw exception instead of a readable message.
        final data = response.data is Map ? response.data['data'] : null;
        final token = (data is Map ? data['accessToken'] : null)?.toString();
        if (token == null || token.isEmpty) {
          state = state.copyWith(
            status: AuthStatus.error,
            error: 'Could not complete sign in. Please try again.',
          );
          return;
        }
        await _storage.write(key: 'jwt_token', value: token);
        tokenSaved = true;

        // Resolve the account the token actually belongs to. Its own role
        // decides the portal — never the role this gateway asked for, since
        // send-otp accepts any identifier under any role and so proves
        // nothing about the account behind it.
        final userResponse = await _apiClient.getCurrentUser();
        final resolved =
            _asUserMap(userResponse.data['data'] ?? userResponse.data) ??
            _asUserMap(data is Map ? data['user'] : null);

        if (resolved == null) {
          await _storage.delete(key: 'jwt_token');
          state = state.copyWith(
            status: AuthStatus.error,
            error:
                'Could not confirm which account this number belongs to. '
                'Please try again.',
          );
          return;
        }

        // The gateway this sign-in came through, and the account's own role.
        final realRole = resolved['role']?.toString().toLowerCase() ?? '';
        final gateway = (state.role ?? 'CUSTOMER').toUpperCase();

        String? denial;
        if (gateway == 'INVESTOR') {
          if (realRole != 'investor') {
            denial =
                'Access denied. This number is not registered to an '
                'Investor account.';
          }
        } else {
          // Customer gateway. The two portals that have their own sign-in must
          // use it rather than arriving through here.
          if (realRole == 'cp') {
            denial =
                'This number is registered as a Channel Partner. '
                'Please sign in from the Channel Partner login.';
          } else if (realRole == 'investor') {
            denial =
                'This number is registered as an Investor. '
                'Please sign in from the Investor Portal login.';
          }
        }

        if (denial != null) {
          // The token was stored a moment ago to read /me; drop it, or the
          // next cold start would restore the very session just refused.
          await _storage.delete(key: 'jwt_token');
          await _storage.delete(key: 'cached_user');
          state = state.copyWith(status: AuthStatus.error, error: denial);
          return;
        }

        await _cacheUser(resolved);
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: resolved,
          role: resolved['role']?.toString(),
        );
      } else {
        state = state.copyWith(status: AuthStatus.error, error: 'Invalid OTP');
      }
    } catch (e) {
      if (tokenSaved) await _storage.delete(key: 'jwt_token');
      // Was e.toString(), which dumped the raw DioException at the user. A 400
      // here means a wrong/expired code; a 403 means the account isn't allowed
      // in this portal.
      state = state.copyWith(
        status: AuthStatus.error,
        error: friendlyApiError(
          e,
          fallback: 'That code is incorrect or has expired. Please try again.',
        ),
      );
    }
  }

  Future<void> logout() async {
    // Flip to the guest state FIRST so the UI switches to the guest shell
    // instantly — the token is then cleared in the background. Awaiting the
    // secure-storage (Android Keystore) delete before updating state stalls
    // logout by 100ms+ on real devices, which is the lag users noticed.
    //
    // Keep bootstrapped=true so `/home` resolves straight to the guest shell.
    // A fresh AuthState() defaults bootstrapped=false, which would trap
    // post-logout navigation on the cold-start SplashScreen.
    state = AuthState(status: AuthStatus.initial, bootstrapped: true);
    unawaited(_forgetSession());
  }

  /// Clears the stored token and profile and removes this phone from push
  /// notifications.
  /// The token is read first so the removal call stays signed even though the
  /// stored copy is deleted alongside it.
  Future<void> _forgetSession() async {
    final jwt = await _storage.read(key: 'jwt_token');
    // Both at once, before the network call: the next person may sign in, or
    // the app be closed, while that is still on its way.
    final cleared = Future.wait([
      _storage.delete(key: 'jwt_token'),
      _storage.delete(key: 'cached_user'),
    ]);
    if (jwt != null) {
      await PushNotifications.unregister(_apiClient, authToken: jwt);
    }
    await cleared;
  }

  void reset() {
    state = AuthState();
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AuthNotifier(apiClient);
});
