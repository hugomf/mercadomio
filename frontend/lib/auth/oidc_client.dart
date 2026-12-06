import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'auth_config.dart';
import 'auth_models.dart';

/// OIDC Authorization Code + PKCE (RFC 7636).
///
/// The entire protocol surface lives here; credentials and enrollment rules
/// stay in UserBrew. mercadomio never sees the password or the provider
/// assertion — it only receives an authorization code.
class OidcClient {
  OidcClient({
    required this.config,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final AuthConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 20);

  /// Exchanges an authorization code for tokens at the token endpoint.
  Future<AuthTokens> exchangeCode({
    required String code,
    required String verifier,
    required String redirectUri,
  }) async {
    final response = await _postJson(config.tokenUri, {
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': config.clientId,
      'code_verifier': verifier,
    });
    return AuthTokens.fromTokenResponse(response);
  }

  /// Refreshes an access token using the refresh token.
  Future<AuthTokens> refresh(String refreshToken) async {
    final response = await _postJson(config.tokenUri, {
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
      'client_id': config.clientId,
    });
    return AuthTokens.fromTokenResponse(response);
  }

  /// Best-effort revocation; a failure must not block local sign-out.
  Future<void> revoke(String token, String hint) async {
    try {
      await _postJson(config.revokeUri, {
        'token': token,
        'token_type_hint': hint,
        'client_id': config.clientId,
      });
    } catch (_) {
      // Ignore.
    }
  }

  Future<Map<String, dynamic>> _postJson(Uri uri, Map<String, String> body) async {
    http.Response response;
    try {
      response = await _http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on http.ClientException catch (error) {
      throw AuthException('Could not reach UserBrew at $uri (${error.message}).');
    }
    final decoded = _decode(response);
    if (response.statusCode >= 400) {
      final message =
          decoded['error_description'] ?? decoded['error'] ?? decoded['message'] ??
              'UserBrew request failed (HTTP ${response.statusCode}).';
      throw AuthException(message.toString(), statusCode: response.statusCode);
    }
    return decoded;
  }

  Map<String, dynamic> _decode(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // Fall through.
    }
    return const {};
  }

  void close() => _http.close();
}

/// PKCE helpers.
class Pkce {
  static final _chars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  static final _random = Random.secure();

  static ({String verifier, String challenge}) generate() {
    final verifier =
        List.generate(64, (_) => _chars[_random.nextInt(_chars.length)]).join();
    return (verifier: verifier, challenge: challengeFromVerifier(verifier));
  }

  static String challengeFromVerifier(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }
}

/// Random state / nonce value.
String generateState({int length = 24}) {
  final random = Random.secure();
  final bytes = List<int>.generate(length, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}
