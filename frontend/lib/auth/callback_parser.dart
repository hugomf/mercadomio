enum CallbackKind { signedIn, enrollmentRequired, error, ignored }

/// Parsed result of the mercadomio://auth/callback deep link.
class CallbackResult {
  const CallbackResult._({
    required this.kind,
    required this.uri,
    this.code,
    this.state,
    this.enrollmentStateToken,
    this.error,
  });

  final CallbackKind kind;
  final Uri uri;
  final String? code;
  final String? state;
  final String? enrollmentStateToken;
  final String? error;
}

/// Parses what UserBrew sends back to mercadomio:
///
/// 1. OIDC authorization response: `mercadomio://auth/callback?code=…&state=…`
/// 2. Client-rendered enrollment hand-off:
///    `mercadomio://auth/callback?enrollment=1&state=<flow token>`
/// 3. Errors: `?error=…&error_description=…`
class CallbackParser {
  const CallbackParser._();

  static CallbackResult parse(Uri uri) {
    final params = uri.queryParameters;

    final error = params['error'];
    if (error != null && error.isNotEmpty) {
      final description = params['error_description'];
      return CallbackResult._(
        kind: CallbackKind.error,
        uri: uri,
        error: (description == null || description.isEmpty) ? error : description,
      );
    }

    final enrollment = params['enrollment'];
    final state = params['state'];
    if (enrollment == '1' && state != null && state.isNotEmpty) {
      return CallbackResult._(
        kind: CallbackKind.enrollmentRequired,
        uri: uri,
        enrollmentStateToken: state,
      );
    }

    final code = params['code'];
    if (code != null && code.isNotEmpty) {
      return CallbackResult._(
        kind: CallbackKind.signedIn,
        uri: uri,
        code: code,
        state: state,
      );
    }

    return CallbackResult._(kind: CallbackKind.ignored, uri: uri);
  }

  static bool isCallback(Uri uri) =>
      uri.queryParameters.containsKey('code') ||
      uri.queryParameters.containsKey('enrollment') ||
      uri.queryParameters.containsKey('error');
}
