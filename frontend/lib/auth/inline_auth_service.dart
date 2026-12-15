import 'dart:async';

import 'package:get/get.dart';
import 'package:app_links/app_links.dart';
import 'package:url_launcher/url_launcher.dart';

import 'auth_config.dart';
import 'auth_models.dart';
import 'auth_storage.dart';
import 'callback_parser.dart';
import 'oidc_client.dart';
import 'userbrew_client.dart';

/// mercadomio's inline auth service. The app owns its login and registration
/// pages; UserBrew verifies credentials, runs MFA/enrollment, and issues the
/// OIDC authorization code that is exchanged for the JWT used against the
/// mercadomio backend.
class InlineAuthService extends GetxService {
  static InlineAuthService get to => Get.find();

  final AuthConfig _config;
  final UserbrewClient _client;
  final OidcClient _oidc;
  final AuthStorage _storage;

  final Rx<AuthStatus> _status = AuthStatus.initializing.obs;
  final Rx<AuthTokens?> _tokens = Rx<AuthTokens?>(null);
  final Rx<UserProfile?> _profile = Rx<UserProfile?>(null);
  final RxString _error = ''.obs;

  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSubscription;
  final Set<String> _seenLinks = {};

  AuthConfig get config => _config;
  AuthStatus get status => _status.value;
  Rx<AuthStatus> get statusRx => _status;
  UserProfile? get profile => _profile.value;
  AuthTokens? get tokens => _tokens.value;
  String? get error => _error.value.isEmpty ? null : _error.value;
  bool get isAuthenticated => _tokens.value != null &&
      _tokens.value!.accessToken.isNotEmpty &&
      _profile.value != null;
  bool get isBusy =>
      _status.value == AuthStatus.initializing ||
      _status.value == AuthStatus.completing ||
      _status.value == AuthStatus.signingIn;

  InlineAuthService({
    AuthConfig? config,
    UserbrewClient? client,
    OidcClient? oidc,
    AuthStorage? storage,
  })  : _config = config ?? AuthConfig.fromEnvironment(),
        _client = client ?? UserbrewClient(config: config ?? AuthConfig.fromEnvironment()),
        _oidc = oidc ?? OidcClient(config: config ?? AuthConfig.fromEnvironment()),
        _storage = storage ?? SecureAuthStorage();

  @override
  void onInit() {
    super.onInit();
    unawaited(bootstrap());
  }

  @override
  void onClose() {
    _linkSubscription?.cancel();
    _client.close();
    _oidc.close();
    super.onClose();
  }

  // ── Bootstrap ─────────────────────────────────────────────────────────────

  Future<void> bootstrap() async {
    _status.value = AuthStatus.initializing;

    // Deep-link stream. Platform channels are unavailable in widget tests, so
    // guard the whole setup; errors are logged, never thrown.
    try {
      _linkSubscription = _appLinks.uriLinkStream.listen(
        (uri) => unawaited(_handleLink(uri, source: 'stream')),
        onError: (Object error) => _log('Deep link stream error: $error'),
      );
    } catch (error) {
      _log('Deep link stream unavailable: $error');
    }

    // Web: the browser lands here after /oauth/authorize or enrollment POST.
    if (GetPlatform.isWeb && CallbackParser.isCallback(Uri.base)) {
      await _handleLink(Uri.base, source: 'launch');
    }

    // Mobile: initial deep link that launched the app.
    if (_status.value == AuthStatus.initializing) {
      try {
        final initial = await _appLinks.getInitialLink();
        if (initial != null) {
          await _handleLink(initial, source: 'launch');
        }
      } catch (error) {
        _log('Could not read the launch link: $error');
      }
    }

    // Reload while enrollment tab is open: URL was scrubbed, token from storage.
    if (_status.value == AuthStatus.initializing) {
      final pending = await _storage.read();
      final enrollmentToken = pending?.enrollmentStateToken;
      if (enrollmentToken != null && enrollmentToken.isNotEmpty) {
        try {
          final session = await _client.fetchEnrollmentIdentity(enrollmentToken);
          final fields = await _client.fetchEnrollmentSchema(enrollmentToken);
          _profile.value = null;
          _tokens.value = null;
          _status.value = AuthStatus.enrollmentRequired;
          // Stored for the enrollment screen to consume.
          _pendingEnrollment = EnrollmentSession(
            stateToken: enrollmentToken,
            identity: session,
            fields: fields,
          );
          return;
        } catch (error) {
          _log('Stored enrollment expired: $error');
        }
      }
    }

    if (_status.value == AuthStatus.initializing) {
      await _restoreStoredSession();
    }
    if (_status.value == AuthStatus.initializing) {
      _status.value = AuthStatus.unauthenticated;
    }
  }

  EnrollmentSession? _pendingEnrollment;
  EnrollmentSession? get pendingEnrollment => _pendingEnrollment;

  // ── Password login ────────────────────────────────────────────────────────

  Future<void> signInWithPassword({
    required String identifier,
    required String password,
  }) async {
    _error.value = '';
    _status.value = AuthStatus.signingIn;
    try {
      final result = await _client.loginWithPassword(
        identifier: identifier,
        password: password,
      );
      await _applyLoginResult(result);
    } on AuthException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail(e.toString());
    }
  }

  /// Creates a password account, then signs in so the OIDC leg can issue the
  /// authorization code. UserBrew's static registration does not return a
  /// session, so sign-up is followed by a normal password login.
  Future<void> signUpWithPassword({
    required String username,
    required String email,
    required String password,
  }) async {
    _error.value = '';
    _status.value = AuthStatus.signingIn;
    try {
      await _client.registerWithPassword(
        username: username,
        email: email,
        password: password,
      );
      final result = await _client.loginWithPassword(
        identifier: email,
        password: password,
      );
      await _applyLoginResult(result);
    } on AuthException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail(e.toString());
    }
  }

  /// Continue an MFA / challenge step.
  Future<void> submitChallenge(Map<String, String> values) async {
    final challenge = _pendingChallenge;
    if (challenge == null) return;
    _error.value = '';
    _status.value = AuthStatus.signingIn;
    try {
      final input = challenge.fields.isEmpty
          ? Map<String, dynamic>.from(values)
          : <String, dynamic>{'values': values};
      final result = await _client.submitLoginStep(
        stateToken: challenge.stateToken,
        input: input,
      );
      _pendingChallenge = null;
      await _applyLoginResult(result);
    } on AuthException catch (e) {
      _status.value = AuthStatus.challenge;
      _fail(e.message);
    } catch (e) {
      _status.value = AuthStatus.challenge;
      _fail(e.toString());
    }
  }

  LoginChallenge? _pendingChallenge;
  LoginChallenge? get pendingChallenge => _pendingChallenge;

  /// "Continue with Google": opens the system browser to UserBrew's authorize
  /// endpoint with `login_hint=google` and `enrollment_ui=app`. A new identity
  /// is handed back via the mercadomio://auth/callback deep link.
  Future<void> signInWithSocial() async {
    _error.value = '';
    _status.value = AuthStatus.signingIn;
    try {
      await _beginAuthorization(
        loginHint: 'google',
        enrollmentUi: 'app',
      );
    } on AuthException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail(e.toString());
    }
  }

  // ── Enrollment ────────────────────────────────────────────────────────────

  /// "Create my account" on the client-rendered enrollment form.
  Future<void> submitEnrollment(Map<String, String> values) async {
    final enrollment = _pendingEnrollment;
    if (enrollment == null) return;
    _error.value = '';
    _status.value = AuthStatus.signingIn;
    try {
      await _client.submitEnrollment(enrollment, values);
    } on AuthException catch (e) {
      _status.value = AuthStatus.enrollmentRequired;
      _fail(e.message);
    } catch (e) {
      _status.value = AuthStatus.enrollmentRequired;
      _fail(e.toString());
    }
  }

  void backToLogin() {
    _pendingEnrollment = null;
    _pendingChallenge = null;
    _error.value = '';
    _status.value = AuthStatus.unauthenticated;
  }

  // ── Session ───────────────────────────────────────────────────────────────

  Future<void> refreshProfile() async {
    final tokens = _tokens.value;
    if (tokens == null) return;
    _error.value = '';
    try {
      final profile = await _client.fetchProfile(tokens.accessToken);
      _profile.value = profile;
    } on AuthException catch (e) {
      if (e.isUnauthorized) {
        await signOut();
        return;
      }
      _error.value = e.message;
    } catch (e) {
      _error.value = e.toString();
    }
  }

  Future<void> updateProfile({
    String? displayName,
    String? phoneNumber,
    String? avatarUrl,
  }) async {
    final tokens = _tokens.value;
    if (tokens == null) return;
    _error.value = '';
    _status.value = AuthStatus.completing;
    try {
      await _client.updateProfile(
        tokens.accessToken,
        displayName: displayName,
        phoneNumber: phoneNumber,
        avatarUrl: avatarUrl,
      );
      _profile.value = await _client.fetchProfile(tokens.accessToken);
    } on AuthException catch (e) {
      _error.value = e.message;
    } catch (e) {
      _error.value = e.toString();
    } finally {
      _status.value = AuthStatus.authenticated;
    }
  }

  Future<void> signOut() async {
    final tokens = _tokens.value;
    _tokens.value = null;
    _profile.value = null;
    _pendingEnrollment = null;
    _pendingChallenge = null;
    _error.value = '';
    _status.value = AuthStatus.unauthenticated;
    await _storage.clear();
    if (tokens != null) {
      await _client.logout(tokens);
    }
  }

  void clearError() {
    if (_error.value.isEmpty) return;
    _error.value = '';
  }

  void addLog(String message) => _log(message);

  // ── Internal ──────────────────────────────────────────────────────────────

  Future<void> _applyLoginResult(LoginResult result) async {
    switch (result) {
      case LoginChallengeResult(:final challenge):
        _pendingChallenge = challenge;
        _status.value = AuthStatus.challenge;
      case LoginRedirectResult(:final url):
        await _openInBrowser(url);
      case LoginCompleteResult():
        // Credentials verified; IdP session cookie set. Continue OIDC so
        // UserBrew issues the authorization code to our callback.
        _status.value = AuthStatus.signingIn;
        await _beginAuthorization();
    }
  }

  Future<void> _beginAuthorization({
    String? loginHint,
    String? enrollmentUi,
  }) async {
    final pair = Pkce.generate();
    final state = generateState();

    final stored = await _storage.read();
    await _storage.write(StoredAuth(
      tokens: stored?.tokens,
      pending: PendingAuth(verifier: pair.verifier, state: state),
      enrollmentStateToken: stored?.enrollmentStateToken,
    ));

    await _openInBrowser(
      _config.authorizeUri(
        state: state,
        challenge: pair.challenge,
        loginHint: loginHint,
        enrollmentUi: enrollmentUi,
      ).toString(),
    );
  }

  /// Exchanges the callback code for tokens and loads the profile.
  Future<void> _completeAuthorization({
    required String code,
    String? state,
  }) async {
    final stored = await _storage.read();
    final pending = stored?.pending;
    if (pending == null) {
      _fail('No pending sign-in found. Start sign-in again.');
      return;
    }
    if (state != null && pending.state != state) {
      _fail('State mismatch — possible CSRF. Start sign-in again.');
      return;
    }

    _error.value = '';
    _status.value = AuthStatus.completing;
    try {
      final tokens = await _oidc.exchangeCode(
        code: code,
        verifier: pending.verifier,
        redirectUri: _config.redirectUri,
      );
      final profile = await _client.fetchProfile(tokens.accessToken);
      await _storage.write(StoredAuth(tokens: tokens));
      _tokens.value = tokens;
      _profile.value = profile;
      _pendingEnrollment = null;
      _pendingChallenge = null;
      _error.value = '';
      _status.value = AuthStatus.authenticated;
    } on AuthException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail(e.toString());
    }
  }

  Future<void> _restoreStoredSession() async {
    try {
      final stored = await _storage.read();
      final tokens = stored?.tokens;
      if (tokens == null || tokens.accessToken.isEmpty) return;

      var current = tokens;
      if (current.isExpired) {
        if (!current.hasRefreshToken) {
          await _storage.clear();
          return;
        }
        current = await _oidc.refresh(current.refreshToken!);
        await _storage.write(StoredAuth(tokens: current));
      }

      try {
        final profile = await _client.fetchProfile(current.accessToken);
        await _storage.write(StoredAuth(tokens: current));
        _tokens.value = current;
        _profile.value = profile;
        _status.value = AuthStatus.authenticated;
      } on AuthException catch (e) {
        if (!e.isUnauthorized || !current.hasRefreshToken) {
          await _storage.clear();
          return;
        }
        current = await _oidc.refresh(current.refreshToken!);
        final profile = await _client.fetchProfile(current.accessToken);
        await _storage.write(StoredAuth(tokens: current));
        _tokens.value = current;
        _profile.value = profile;
        _status.value = AuthStatus.authenticated;
      }
    } catch (error) {
      _log('Session restore failed: $error');
      await _storage.clear();
    }
  }

  /// Public entry point for callback URLs (web /auth/callback route, or manual
  /// deep-link dispatch). Delegates to the private link handler.
  Future<void> handleDeepLink(Uri uri) async {
    await _handleLink(uri, source: 'callback');
  }

  Future<void> _handleLink(Uri uri, {required String source}) async {
    if (!_seenLinks.add(uri.toString())) return;

    final result = CallbackParser.parse(uri);
    _log('Link ($source): $_redact(uri) -> ${result.kind.name}');
    if (result.kind == CallbackKind.ignored) return;

    _scrubCallbackUrl();

    switch (result.kind) {
      case CallbackKind.ignored:
        return;
      case CallbackKind.error:
        _fail(result.error ?? 'Sign-in failed.');
      case CallbackKind.enrollmentRequired:
        _tokens.value = null;
        _profile.value = null;
        _pendingChallenge = null;
        _error.value = '';
        _status.value = AuthStatus.completing;
        try {
          final token = result.enrollmentStateToken!;
          final identity = await _client.fetchEnrollmentIdentity(token);
          final fields = await _client.fetchEnrollmentSchema(token);
          _pendingEnrollment = EnrollmentSession(
            stateToken: token,
            identity: identity,
            fields: fields,
          );
          await _storage.write(StoredAuth(
            enrollmentStateToken: token,
          ));
          _status.value = AuthStatus.enrollmentRequired;
          _log('Enrollment required for ${identity.email}');
        } on AuthException catch (e) {
          _fail(e.message);
        } catch (e) {
          _fail(e.toString());
        }
      case CallbackKind.signedIn:
        _error.value = '';
        _status.value = AuthStatus.completing;
        try {
          await _completeAuthorization(
            code: result.code!,
            state: result.state,
          );
        } on AuthException catch (e) {
          _fail(e.message);
        } catch (e) {
          _fail(e.toString());
        }
    }
  }

  void _fail(String message) {
    _error.value = message;
    _status.value = _pendingChallenge != null
        ? AuthStatus.challenge
        : (_pendingEnrollment != null
            ? AuthStatus.enrollmentRequired
            : AuthStatus.unauthenticated);
    _log('Error: $message');
  }

  String _redact(Uri uri) {
    final safe = Map<String, String>.from(uri.queryParameters);
    for (final key in const ['access_token', 'refresh_token', 'token', 'code']) {
      if (safe.containsKey(key)) safe[key] = '<redacted>';
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      path: uri.path,
      queryParameters: safe.isEmpty ? null : safe,
    ).toString();
  }

  void _log(String message) {
    final now = DateTime.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    _logList.insert(0, '$stamp  $message');
    if (_logList.length > 50) _logList.removeLast();
  }

  final List<String> _logList = [];

  // ── Platform bridging (overridable for tests) ─────────────────────────────

  Future<void> _openInBrowser(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      throw const AuthException('No se pudo abrir el navegador');
    }
  }

  void _scrubCallbackUrl() {
    // No address bar to scrub outside the web build.
  }
}
