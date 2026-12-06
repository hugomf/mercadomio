import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_storage/get_storage.dart';

import 'auth_models.dart';

/// Persists the session, PKCE verifier/state and pending enrollment token.
///
/// Flutter Secure Storage is the primary store (Keychain iOS,
/// EncryptedSharedPreferences Android, WebCrypto/localStorage web). get_storage
/// is kept as a fallback so the existing mercadomio token storage keeps working.
abstract class AuthStorage {
  Future<StoredAuth?> read();
  Future<void> write(StoredAuth value);
  Future<void> clear();
}

/// Secure storage with a get_storage fallback.
class SecureAuthStorage implements AuthStorage {
  SecureAuthStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const _key = 'mercadomio.auth.v1';

  final FlutterSecureStorage _storage;
  final _box = GetStorage('auth');
  StoredAuth? _memoryFallback;

  @override
  Future<StoredAuth?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return _memoryFallback;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return _memoryFallback;
      return StoredAuth.fromJson(json);
    } catch (error) {
      debugPrint('SecureAuthStorage.read failed: $error');
      return _memoryFallback;
    }
  }

  @override
  Future<void> write(StoredAuth value) async {
    _memoryFallback = value;
    try {
      await _storage.write(key: _key, value: jsonEncode(value.toJson()));
    } catch (error) {
      debugPrint('SecureAuthStorage.write failed: $error');
    }
    try {
      _box.write('accessToken', value.tokens?.accessToken ?? '');
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    _memoryFallback = null;
    try {
      await _storage.delete(key: _key);
    } catch (error) {
      debugPrint('SecureAuthStorage.clear failed: $error');
    }
    try {
      _box.remove('accessToken');
      _box.remove('refreshToken');
    } catch (_) {}
  }
}

/// In-memory storage, useful for tests and previews.
class MemoryAuthStorage implements AuthStorage {
  StoredAuth? _value;

  @override
  Future<StoredAuth?> read() async => _value;

  @override
  Future<void> write(StoredAuth value) async => _value = value;

  @override
  Future<void> clear() async => _value = null;
}
