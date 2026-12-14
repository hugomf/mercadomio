import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;

import '../auth/inline_auth_service.dart';
import '../models/user.dart';

/// MercadoMío's auth service. The app owns its login and registration pages
/// (inline enrollment); UserBrew verifies credentials, runs MFA/enrollment and
/// issues the OIDC code that is exchanged for the JWT used against the
/// mercadomio backend.
///
/// Public API is kept stable so the rest of the app (profile, addresses,
/// wishlist, cart, checkout) keeps working unchanged.
class AuthService extends GetxService {
  static AuthService get to => Get.find();

  final _currentUser = Rx<User?>(null);
  final _isLoading = false.obs;

  // Lazy so widget tests that never touch persistence don't require the
  // path_provider plugin (GetStorage initializes on first use).
  GetStorage? _storageInstance;
  GetStorage get _storage => _storageInstance ??= GetStorage('auth');

  // Inline auth (owns login/registration/token storage). Lazy so tests that
  // only render widgets (without a full auth stack) keep working.
  InlineAuthService? _inline;
  InlineAuthService get inline =>
      _inline ??= Get.find<InlineAuthService>();

  // TEMP: used only by the screenshot compare entry point to inject a test token.
  String? _tokenForCompare;

  /// TEMP: used only by the screenshot compare entry point to inject a test token.
  void setTokenForCompare(String t) => _tokenForCompare = t;

  User? get currentUser => _currentUser.value;
  String? get token => _tokenForCompare ?? _inline?.tokens?.accessToken;
  bool get isAuthenticated =>
      (_tokenForCompare ?? '').isNotEmpty || (_inline?.isAuthenticated ?? false);
  bool get isLoading => _isLoading.value || (_inline?.isBusy ?? false);

  Map<String, String> get authHeaders {
    final t = token;
    if (t != null && t.isNotEmpty) {
      return {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $t',
      };
    }
    return {'Content-Type': 'application/json'};
  }

  @override
  void onInit() {
    super.onInit();
    // Register the inline auth dependency if present (production always puts
    // it before AuthService). Tests that only render widgets may skip it.
    if (Get.isRegistered<InlineAuthService>()) {
      _inline = Get.find<InlineAuthService>();
      // When the inline flow establishes a session, load the mercadomio profile
      // from the backend so currentUser reflects the logged-in customer.
      ever(_inline!.statusRx, (_) async {
        if (_inline!.isAuthenticated) {
          await getProfile();
        }
      });
    }
    unawaited(_restoreSessionIfNeeded());
  }

  Future<void> _restoreSessionIfNeeded() async {
    // InlineAuthService.bootstrap() already restores the stored session. If it
    // ended authenticated, ensure the mercadomio profile is loaded.
    if (_inline != null && _inline!.isAuthenticated) {
      await getProfile();
    }
  }

  /// Password login: posts credentials to UserBrew, then completes OIDC via the
  /// mercadomio://auth/callback deep link (mobile) or /auth/callback (web).
  Future<void> login({
    required String identifier,
    required String password,
  }) async {
    _isLoading.value = true;
    try {
      await inline.signInWithPassword(
        identifier: identifier,
        password: password,
      );
    } catch (e) {
      rethrow;
    } finally {
      _isLoading.value = false;
    }
  }

  /// Social (Google) login: opens the system browser to UserBrew with
  /// login_hint=google; the callback deep link completes enrollment/login.
  Future<void> loginWithGoogle() async {
    _isLoading.value = true;
    try {
      await inline.signInWithSocial();
    } catch (e) {
      rethrow;
    } finally {
      _isLoading.value = false;
    }
  }

  /// Email/password registration: creates the UserBrew account, then signs in
  /// and completes OIDC via the callback deep link (same as [login]).
  Future<void> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    _isLoading.value = true;
    try {
      await inline.signUpWithPassword(
        username: username,
        email: email,
        password: password,
      );
    } finally {
      _isLoading.value = false;
    }
  }

  /// Handles the web /auth/callback redirect (code/state/error query params).
  /// Mobile uses app_links instead.
  Future<bool> handleCallback({
    String? code,
    String? state,
    String? error,
  }) async {
    try {
      _isLoading.value = true;
      if (error != null && error.isNotEmpty) {
        throw _InlineAuthException('Login cancelado por el proveedor: $error');
      }
      final uri = Uri.parse('http://localhost:5201/auth/callback').replace(
        queryParameters: {
          if (code != null && code.isNotEmpty) 'code': code,
          if (state != null && state.isNotEmpty) 'state': state,
          if (error != null && error.isNotEmpty) 'error': error,
        }..removeWhere((_, v) => v == null),
      );
      await inline.handleDeepLink(uri);
      return inline.isAuthenticated;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading.value = false;
    }
  }

  Future<bool> logout() async {
    await _clearAuthData();
    try {
      await inline.signOut();
    } catch (_) {
      // Ignore backend errors during logout.
    }
    return true;
  }

  Future<User?> getProfile() async {
    if (!isAuthenticated) return null;
    try {
      final apiUrl = await _getApiUrl();
      final response = await http.get(
        Uri.parse('$apiUrl/api/auth/profile'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        final user = User.fromJson(responseData['user']);
        _currentUser.value = user;
        return user;
      } else {
        await _clearAuthData();
        return null;
      }
    } catch (e) {
      await _clearAuthData();
      return null;
    }
  }

  Future<bool> updateProfile(Map<String, dynamic> updates) async {
    if (!isAuthenticated) return false;
    try {
      _isLoading.value = true;
      final apiUrl = await _getApiUrl();
      final response = await http.put(
        Uri.parse('$apiUrl/api/auth/profile'),
        headers: authHeaders,
        body: jsonEncode(updates),
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        final updatedUser = User.fromJson(responseData['user']);
        _currentUser.value = updatedUser;
        return true;
      } else {
        throw responseData['message'] ?? 'Update failed';
      }
    } catch (e) {
      throw e.toString();
    } finally {
      _isLoading.value = false;
    }
  }

  Future<bool> verifyToken() async {
    if (!isAuthenticated) return false;
    try {
      final apiUrl = await _getApiUrl();
      final response = await http.get(
        Uri.parse('$apiUrl/api/auth/verify'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      return response.statusCode == 200 &&
          responseData['success'] == true &&
          responseData['user'] != null;
    } catch (e) {
      return false;
    }
  }

  Future<void> _clearAuthData() async {
    _currentUser.value = null;
    _tokenForCompare = null;
    await _storage.remove('accessToken');
    await _storage.remove('refreshToken');
  }

  // Initialize service - restore persisted session on app start.
  Future<void> init() async {
    final stored = _storage.read<String>('accessToken');
    if (stored != null && stored.isNotEmpty) {
      _tokenForCompare = stored;
      await getProfile();
    }
  }

  // User shopping profile methods (unchanged; read token from inline service).
  Future<List<Map<String, dynamic>>> getUserAddresses() async {
    if (!isAuthenticated) return [];
    try {
      final apiUrl = await _getApiUrl();
      final response = await http.get(
        Uri.parse('$apiUrl/api/auth/addresses'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        return List<Map<String, dynamic>>.from(responseData['addresses'] ?? []);
      } else {
        throw responseData['message'] ?? 'Failed to get addresses';
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<bool> addUserAddress(Map<String, dynamic> addressData) async {
    if (!isAuthenticated) return false;
    try {
      _isLoading.value = true;
      final apiUrl = await _getApiUrl();
      final response = await http.post(
        Uri.parse('$apiUrl/api/auth/addresses'),
        headers: authHeaders,
        body: jsonEncode(addressData),
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 201 && responseData['success'] == true) {
        return true;
      } else {
        throw responseData['message'] ?? 'Failed to add address';
      }
    } catch (e) {
      throw e.toString();
    } finally {
      _isLoading.value = false;
    }
  }

  Future<List<Map<String, dynamic>>> getUserPaymentMethods() async {
    if (!isAuthenticated) return [];
    try {
      final apiUrl = await _getApiUrl();
      final response = await http.get(
        Uri.parse('$apiUrl/api/auth/payment-methods'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        return List<Map<String, dynamic>>.from(responseData['paymentMethods'] ?? []);
      } else {
        throw responseData['message'] ?? 'Failed to get payment methods';
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<bool> addUserPaymentMethod(Map<String, dynamic> paymentMethodData) async {
    if (!isAuthenticated) return false;
    try {
      _isLoading.value = true;
      final apiUrl = await _getApiUrl();
      final response = await http.post(
        Uri.parse('$apiUrl/api/auth/payment-methods'),
        headers: authHeaders,
        body: jsonEncode(paymentMethodData),
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 201 && responseData['success'] == true) {
        return true;
      } else {
        throw responseData['message'] ?? 'Failed to add payment method';
      }
    } catch (e) {
      throw e.toString();
    } finally {
      _isLoading.value = false;
    }
  }

  Future<List<String>> getUserWishlist() async {
    if (!isAuthenticated) return [];
    try {
      final apiUrl = await _getApiUrl();
      final response = await http.get(
        Uri.parse('$apiUrl/api/auth/wishlist'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        return List<String>.from(responseData['wishlist'] ?? []);
      } else {
        throw responseData['message'] ?? 'Failed to get wishlist';
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<bool> addToWishlist(String productId) async {
    if (!isAuthenticated) return false;
    try {
      _isLoading.value = true;
      final apiUrl = await _getApiUrl();
      final response = await http.post(
        Uri.parse('$apiUrl/api/auth/wishlist/$productId'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        return true;
      } else {
        throw responseData['message'] ?? 'Failed to add to wishlist';
      }
    } catch (e) {
      throw e.toString();
    } finally {
      _isLoading.value = false;
    }
  }

  Future<bool> removeFromWishlist(String productId) async {
    if (!isAuthenticated) return false;
    try {
      _isLoading.value = true;
      final apiUrl = await _getApiUrl();
      final response = await http.delete(
        Uri.parse('$apiUrl/api/auth/wishlist/$productId'),
        headers: authHeaders,
      );
      final responseData = jsonDecode(response.body);
      if (response.statusCode == 200 && responseData['success'] == true) {
        return true;
      } else {
        throw responseData['message'] ?? 'Failed to remove from wishlist';
      }
    } catch (e) {
      throw e.toString();
    } finally {
      _isLoading.value = false;
    }
  }

  Future<String> _getApiUrl() async {
    await dotenv.load();
    return dotenv.env['API_URL'] ?? 'http://localhost:5200';
  }
}

/// Thrown when the inline auth layer cannot reach UserBrew.
class _InlineAuthException implements Exception {
  const _InlineAuthException(this.message);
  final String message;
  @override
  String toString() => message;
}
