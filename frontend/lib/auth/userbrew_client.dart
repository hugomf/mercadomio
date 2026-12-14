import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_config.dart';
import 'auth_models.dart';

/// Thin wrapper over every UserBrew public call mercadomio makes.
///
/// The login endpoints are the same ones UserBrew's hosted UI uses: the forms
/// are ours, credential verification / MFA / enrollment rules are UserBrew's.
class UserbrewClient {
  UserbrewClient({required this.config, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final AuthConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 20);
  String? _csrfToken;

  /// UserBrew's CSRF middleware asks for a double-submit token when the request
  /// carries an `__Host-idp_session` cookie. Priming is a no-op when there is
  /// no session.
  Future<void> primeCsrfToken() async {
    try {
      final response = await _http
          .get(config.csrfUri, headers: const {'Accept': 'application/json'})
          .timeout(_timeout);
      if (response.statusCode >= 400) return;
      final json = _decodeObject(response);
      final token = json['token'];
      if (token is String && token.isNotEmpty) _csrfToken = token;
    } catch (_) {
      // No session, no token: the pre-auth endpoints do not need one.
    }
  }

  Map<String, String> get _csrfHeaders =>
      _csrfToken == null ? const {} : {'x-csrf-token': _csrfToken!};

  // ── Client-rendered login ─────────────────────────────────────────────────

  Future<LoginResult> loginWithPassword({
    required String identifier,
    required String password,
  }) async {
    final response = await _sendJson(
      'POST',
      config.hostedUri('/session'),
      body: {'email': identifier, 'password': password},
      headers: {
        'X-Hosted-Client-Id': config.clientId,
        ..._csrfHeaders,
      },
      withCredentials: true,
    );
    return _parseLogin(response);
  }

  Future<LoginResult> submitLoginStep({
    required String stateToken,
    required Map<String, dynamic> input,
  }) async {
    final response = await _sendJson(
      'POST',
      config.hostedUri('/login/step'),
      body: {'state_token': stateToken, 'input': input},
      headers: {
        'X-Hosted-Client-Id': config.clientId,
        ..._csrfHeaders,
      },
      withCredentials: true,
    );
    return _parseLogin(response);
  }

  /// Clears the hosted-UI session cookie (best effort).
  Future<void> destroyHostedSession() async {
    try {
      await _http
          .delete(config.hostedUri('/session'), headers: _csrfHeaders)
          .timeout(_timeout);
    } catch (_) {
      // Ignore.
    }
  }

  LoginResult _parseLogin(http.Response response) {
    final json = _decodeObject(response);
    final status = json['status'];
    if (status == 'challenge') {
      return LoginChallengeResult(LoginChallenge.fromJson(json));
    }
    if (status == 'redirect') {
      final url = json['redirect_url'];
      if (url is String && url.isNotEmpty) return LoginRedirectResult(url);
    }
    if (json.containsKey('session')) return LoginCompleteResult();
    throw const AuthException('UserBrew returned an unexpected login response.');
  }

  // ── Client-rendered registration ──────────────────────────────────────────

  /// Creates a password account. UserBrew requires `username`, `email` and
  /// `password`. On the static path it returns `{status: complete}` without a
  /// session, so the caller must sign in afterwards to start the OIDC leg.
  ///
  /// If the application has an enrollment flow bound, UserBrew answers with a
  /// `challenge` that must be continued via `/auth/register/continue`; that
  /// dynamic form is not rendered here, so we surface a clear error instead.
  Future<void> registerWithPassword({
    required String username,
    required String email,
    required String password,
  }) async {
    final response = await _sendJson(
      'POST',
      config.registerUri,
      body: {
        'username': username,
        'email': email,
        'password': password,
      },
      headers: {
        'X-Hosted-Client-Id': config.clientId,
        ..._csrfHeaders,
      },
      withCredentials: true,
    );
    final json = _decodeObject(response);
    if (json['status'] == 'challenge') {
      throw const AuthException(
        'Tu registro requiere verificación adicional en el portal de identidad.',
      );
    }
  }

  // ── Profile ───────────────────────────────────────────────────────────────

  Future<UserProfile> fetchProfile(String accessToken) async {
    final response = await _send(
      () => _http.get(
        Uri.parse('${config.baseUrl}/auth/me'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
      ),
    );
    return UserProfile.fromJson(_decodeObject(response));
  }

  Future<void> updateProfile(
    String accessToken, {
    String? displayName,
    String? phoneNumber,
    String? avatarUrl,
  }) async {
    await _send(
      () => _http.put(
        Uri.parse('${config.baseUrl}/auth/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
        body: jsonEncode({
          'display_name': displayName,
          'phone_number': phoneNumber,
          'avatar_url': avatarUrl,
        }),
      ),
    );
  }

  Future<void> updateAttributes(
    String accessToken,
    Map<String, dynamic> attributes,
  ) async {
    await _send(
      () => _http.patch(
        Uri.parse('${config.baseUrl}/auth/me/attributes'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
        body: jsonEncode({'attributes': attributes}),
      ),
    );
  }

  /// Ends the IdP browser session. Requires the refresh token to revoke the
  /// session; without it the cookie stays and the next authorize skips login.
  Future<void> logout(AuthTokens tokens) async {
    if (!tokens.hasRefreshToken) return;
    try {
      await _send(
        () => _http.post(
          Uri.parse('${config.baseUrl}/auth/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${tokens.accessToken}',
          },
          body: jsonEncode({
            'refresh_token': tokens.refreshToken,
            'access_token': tokens.accessToken,
          }),
        ),
      );
    } catch (_) {
      // A failed revoke must never block local sign-out.
    }
  }

  // ── Client-rendered enrollment ────────────────────────────────────────────

  Future<EnrollmentIdentity> fetchEnrollmentIdentity(String stateToken) async {
    final response = await _send(
      () => _http.get(
        config.enrollmentIdentityUri.replace(
          queryParameters: {'state': stateToken},
        ),
        headers: const {'Accept': 'application/json'},
      ),
    );
    return EnrollmentIdentity.fromJson(_decodeObject(response));
  }

  Future<List<EnrollmentField>> fetchEnrollmentSchema(String stateToken) async {
    final response = await _send(
      () => _http.get(
        config.enrollmentSchemaUri.replace(
          queryParameters: {
            'client_id': config.clientId,
            'state': stateToken,
          },
        ),
        headers: const {'Accept': 'application/json'},
      ),
    );
    final json = _decodeObject(response);
    final raw = json['fields'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => EnrollmentField.fromJson(item.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// Submits the enrollment form as a top-level form POST. The browser follows
  /// /auth/social/continue → /oauth/resume → the app callback with a code.
  /// Web-only: mobile hands enrollment to the hosted page.
  Future<void> submitEnrollment(
    EnrollmentSession session,
    Map<String, String> values,
  ) async {
    await _send(
      () => _http.post(
        config.enrollmentContinueUri,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'state_token': session.stateToken,
          ...values,
        }),
      ),
    );
  }

  // ── Plumbing ──────────────────────────────────────────────────────────────

  Future<http.Response> _sendJson(
    String method,
    Uri uri, {
    required Map<String, dynamic> body,
    Map<String, String> headers = const {},
    bool withCredentials = false,
  }) async {
    return _send(
      () {
        final request = http.Request(method, uri)
          ..headers.addAll({
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            ...headers,
          })
          ..body = jsonEncode(body);
        if (withCredentials) {
          request.headers['X-Requested-With'] = 'XMLHttpRequest';
        }
        return _http.send(request).then(http.Response.fromStream);
      },
    );
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request,
  ) async {
    try {
      final response = await request().timeout(_timeout);
      if (response.statusCode >= 400) {
        throw AuthException(
          _errorMessage(response),
          statusCode: response.statusCode,
        );
      }
      return response;
    } on TimeoutException {
      throw const AuthException(
        'The UserBrew server did not respond. Check that it is running and reachable.',
      );
    } on http.ClientException catch (error) {
      throw AuthException(
        'Could not reach UserBrew at ${config.baseUrl} (${error.message}).',
      );
    }
  }

  Map<String, dynamic> _decodeObject(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // Fall through.
    }
    throw const AuthException('UserBrew returned an unexpected response.');
  }

  String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final message =
            decoded['error_description'] ?? decoded['error'] ?? decoded['message'];
        if (message is String && message.isNotEmpty) return message;
        final error = decoded['error'];
        if (error is Map) {
          final nested = error['message'];
          if (nested is String && nested.isNotEmpty) return nested;
        }
      }
    } catch (_) {
      // Fall through.
    }
    if (response.statusCode == 401) return 'Your session has expired.';
    return 'UserBrew request failed (HTTP ${response.statusCode}).';
  }

  void close() => _http.close();
}
