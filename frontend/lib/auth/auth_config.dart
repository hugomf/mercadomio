import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Runtime configuration for inline auth, sourced from `.env` / the environment.
///
/// mercadomio owns its login and registration pages, so it talks to UserBrew's
/// public auth API directly instead of redirecting to the hosted UI.
@immutable
class AuthConfig {
  const AuthConfig({
    required this.baseUrl,
    required this.clientId,
    required this.redirectUri,
    required this.scope,
  });

  /// UserBrew base URL (the issuer).
  final String baseUrl;

  /// The `mercadomio-shop` OAuth client id.
  final String clientId;

  /// OIDC callback. Mobile: `mercadomio://auth/callback`; web:
  /// `http://localhost:5201/auth/callback`. Must be registered in
  /// `oauth_client.redirect_uris`.
  final String redirectUri;

  /// OIDC scopes requested at the authorize endpoint.
  final String scope;

  factory AuthConfig.fromEnvironment() {
    const defaultIssuer = 'http://localhost:8090';
    const defaultClientId = 'mercadomio-shop';
    const defaultScope = 'openid profile email';

    // dotenv may not be loaded yet (e.g. in widget tests that pump MyApp
    // directly). Fall back to defaults instead of throwing.
    String env(String key, String fallback) {
      try {
        return dotenv.env[key] ?? fallback;
      } catch (_) {
        return fallback;
      }
    }

    final baseUrl = env('USERBREW_ISSUER', defaultIssuer);
    final clientId = env('USERBREW_CLIENT_ID', defaultClientId);
    final redirectOverride = env('USERBREW_REDIRECT_URI', '');
    final scope = env('USERBREW_SCOPE', defaultScope);

    final redirectUri = redirectOverride.isNotEmpty
        ? redirectOverride
        : (kIsWeb
            ? 'http://localhost:5201/auth/callback'
            : 'mercadomio://auth/callback');

    return AuthConfig(
      baseUrl: _trimTrailingSlash(baseUrl),
      clientId: clientId,
      redirectUri: redirectUri,
      scope: scope,
    );
  }

  bool get isConfigured => clientId.isNotEmpty;

  /// OIDC authorization request. mercadomio renders the login form, then sends
  /// the browser here; UserBrew authenticates and returns a code to [redirectUri].
  ///
  /// `loginHint` routes straight to a social provider (e.g. `google`).
  /// `enrollmentUi=app` asks UserBrew to hand an unregistered social identity
  /// back to this app (`?enrollment=1&state=…`) instead of its hosted page.
  Uri authorizeUri({
    required String state,
    required String challenge,
    String? loginHint,
    String? enrollmentUi,
  }) {
    return Uri.parse('$_trimTrailingSlash(baseUrl)/oauth/authorize').replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'scope': scope,
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        if (loginHint != null && loginHint.isNotEmpty) 'login_hint': loginHint,
        if (enrollmentUi != null && enrollmentUi.isNotEmpty) 'enrollment_ui': enrollmentUi,
      },
    );
  }

  Uri get tokenUri => Uri.parse('$_trimTrailingSlash(baseUrl)/oauth/token');

  Uri get revokeUri => Uri.parse('$_trimTrailingSlash(baseUrl)/oauth/revoke');

  /// Client-rendered login endpoints (same ones UserBrew's hosted UI uses).
  Uri hostedUri(String path) =>
      Uri.parse('$_trimTrailingSlash(baseUrl)/api/hosted$path');

  /// Email/password registration. Returns `201 {status: complete}` on the
  /// static path, or a `challenge` when the app has an enrollment flow bound.
  Uri get registerUri => Uri.parse('$_trimTrailingSlash(baseUrl)/auth/register');

  Uri get csrfUri => Uri.parse('$_trimTrailingSlash(baseUrl)/api/v1/csrf-token');

  Uri get enrollmentSchemaUri =>
      Uri.parse('$_trimTrailingSlash(baseUrl)/auth/enrollment-schema');

  Uri get enrollmentIdentityUri =>
      Uri.parse('$_trimTrailingSlash(baseUrl)/auth/social/enrollment-identity');

  Uri get enrollmentContinueUri =>
      Uri.parse('$_trimTrailingSlash(baseUrl)/auth/social/continue');

  static String _trimTrailingSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}
