import 'dart:convert';

/// Auth state shared between the UI and the inline auth service.
enum AuthStatus {
  initializing,
  unauthenticated,
  signingIn,
  challenge,
  completing,
  enrollmentRequired,
  authenticated,
}

/// Access/refresh token pair returned by the OIDC token endpoint.
class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    this.refreshToken,
    this.idToken,
    this.expiresAt,
  });

  final String accessToken;
  final String? refreshToken;
  final String? idToken;
  final DateTime? expiresAt;

  bool get hasRefreshToken => refreshToken != null && refreshToken!.isNotEmpty;

  bool get isExpired {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return DateTime.now().isAfter(expiry.subtract(const Duration(seconds: 30)));
  }

  factory AuthTokens.fromJson(Map<String, dynamic> json) {
    final accessToken = json['access_token'] as String? ?? '';
    return AuthTokens(
      accessToken: accessToken,
      refreshToken: json['refresh_token'] as String?,
      idToken: json['id_token'] as String?,
      expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? '') ??
          expiryFromJwt(accessToken),
    );
  }

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        if (refreshToken != null) 'refresh_token': refreshToken,
        if (idToken != null) 'id_token': idToken,
        if (expiresAt != null) 'expires_at': expiresAt!.toIso8601String(),
      };

  factory AuthTokens.fromTokenResponse(Map<String, dynamic> json) {
    final accessToken = json['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw const AuthException('Token response did not include an access token.');
    }
    final expiresIn = (json['expires_in'] as num?)?.toInt();
    return AuthTokens(
      accessToken: accessToken,
      refreshToken: json['refresh_token'] as String?,
      idToken: json['id_token'] as String?,
      expiresAt: expiresIn == null
          ? expiryFromJwt(accessToken)
          : DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }
}

/// PKCE verifier + state saved across the browser round-trip.
class PendingAuth {
  const PendingAuth({required this.verifier, required this.state});

  final String verifier;
  final String state;

  factory PendingAuth.fromJson(Map<String, dynamic> json) => PendingAuth(
        verifier: json['verifier'] as String? ?? '',
        state: json['state'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'verifier': verifier, 'state': state};
}

/// Everything persisted between page loads / app launches.
class StoredAuth {
  const StoredAuth({
    this.tokens,
    this.pending,
    this.enrollmentStateToken,
  });

  final AuthTokens? tokens;
  final PendingAuth? pending;
  final String? enrollmentStateToken;

  factory StoredAuth.fromJson(Map<String, dynamic> json) => StoredAuth(
        tokens: json['tokens'] is Map
            ? AuthTokens.fromJson((json['tokens'] as Map).cast<String, dynamic>())
            : null,
        pending: json['pending'] is Map
            ? PendingAuth.fromJson((json['pending'] as Map).cast<String, dynamic>())
            : null,
        enrollmentStateToken: json['enrollment_state'] as String?,
      );

  Map<String, dynamic> toJson() => {
        if (tokens != null) 'tokens': tokens!.toJson(),
        if (pending != null) 'pending': pending!.toJson(),
        if (enrollmentStateToken != null) 'enrollment_state': enrollmentStateToken,
      };
}

/// Profile returned by `GET /auth/me`, adapted to mercadomio's User shape.
class UserProfile {
  const UserProfile({
    required this.userId,
    required this.email,
    required this.username,
    this.displayName,
    this.phoneNumber,
    this.avatarUrl,
    this.status,
    this.roles = const [],
    this.permissions = const [],
    this.attributes = const {},
    this.createdAt,
    this.lastLoginAt,
  });

  final String userId;
  final String email;
  final String username;
  final String? displayName;
  final String? phoneNumber;
  final String? avatarUrl;
  final String? status;
  final List<String> roles;
  final List<String> permissions;
  final Map<String, dynamic> attributes;
  final DateTime? createdAt;
  final DateTime? lastLoginAt;

  String get label =>
      (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        userId: json['user_id'] as String? ?? json['id'] as String? ?? '',
        email: json['email'] as String? ?? '',
        username: json['username'] as String? ?? json['email'] as String? ?? '',
        displayName: json['display_name'] as String?,
        phoneNumber: json['phone_number'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        status: json['status'] as String?,
        roles: _stringList(json['roles']),
        permissions: _stringList(json['permissions']),
        attributes: (json['attributes'] as Map?)?.cast<String, dynamic>() ?? const {},
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
        lastLoginAt: DateTime.tryParse(json['last_login_at'] as String? ?? ''),
      );

  static List<String> _stringList(dynamic value) =>
      (value as List?)?.whereType<String>().toList(growable: false) ?? const [];
}

/// One field of the enrollment form, as declared by UserBrew's attribute schema.
class EnrollmentField {
  const EnrollmentField({
    required this.name,
    required this.label,
    required this.type,
    required this.required,
    this.value,
    this.options = const [],
  });

  final String name;
  final String label;
  final String type;
  final bool required;
  final String? value;
  final List<String> options;

  factory EnrollmentField.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    return EnrollmentField(
      name: json['name'] as String? ?? '',
      label: json['label'] as String? ?? json['name'] as String? ?? '',
      type: json['type'] as String? ?? 'text',
      required: json['required'] as bool? ?? false,
      value: json['value'] as String?,
      options: rawOptions is List
          ? rawOptions.whereType<String>().toList(growable: false)
          : const [],
    );
  }
}

/// The pending social identity the app is enrolling.
class EnrollmentIdentity {
  const EnrollmentIdentity({
    required this.name,
    required this.displayName,
    required this.givenName,
    required this.familyName,
    required this.email,
    required this.avatarUrl,
    required this.provider,
  });

  final String name;
  final String displayName;
  final String givenName;
  final String familyName;
  final String email;
  final String avatarUrl;
  final String provider;

  factory EnrollmentIdentity.fromJson(Map<String, dynamic> json) =>
      EnrollmentIdentity(
        name: json['name'] as String? ?? '',
        displayName: json['display_name'] as String? ?? '',
        givenName: json['given_name'] as String? ?? '',
        familyName: json['family_name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        avatarUrl: json['avatar_url'] as String? ?? '',
        provider: json['provider'] as String? ?? '',
      );

  String get label {
    if (name.trim().isNotEmpty) return name;
    if (displayName.trim().isNotEmpty) return displayName;
    return email;
  }
}

/// Client-rendered enrollment session.
class EnrollmentSession {
  const EnrollmentSession({
    required this.stateToken,
    required this.identity,
    required this.fields,
  });

  final String stateToken;
  final EnrollmentIdentity identity;
  final List<EnrollmentField> fields;
}

/// Result of the hosted session / login step.
sealed class LoginResult {
  const LoginResult();
}

class LoginChallengeResult extends LoginResult {
  const LoginChallengeResult(this.challenge);
  final LoginChallenge challenge;
}

class LoginRedirectResult extends LoginResult {
  const LoginRedirectResult(this.url);
  final String url;
}

class LoginCompleteResult extends LoginResult {
  const LoginCompleteResult();
}

/// A login challenge (e.g. MFA / TOTP).
class LoginChallenge {
  const LoginChallenge({
    required this.stateToken,
    required this.component,
    this.data = const {},
  });

  final String stateToken;
  final String component;
  final Map<String, dynamic> data;

  factory LoginChallenge.fromJson(Map<String, dynamic> json) => LoginChallenge(
        stateToken: json['state_token'] as String? ?? '',
        component: json['component'] as String? ?? '',
        data: (json['data'] as Map?)?.cast<String, dynamic>() ?? const {},
      );

  List<EnrollmentField> get fields {
    final raw = data['fields'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => EnrollmentField.fromJson(item.cast<String, dynamic>()))
          .toList(growable: false);
    }
    return const [];
  }

  String? get message => data['message'] as String?;
}

/// Errors surfaced to the UI.
class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// Reads `exp` from a JWT without verifying the signature.
DateTime? expiryFromJwt(String token) {
  final parts = token.split('.');
  if (parts.length < 2) return null;
  try {
    final normalized = base64Url.normalize(parts[1]);
    final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
    if (payload is! Map) return null;
    final exp = payload['exp'];
    if (exp is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true).toLocal();
  } catch (_) {
    return null;
  }
}
