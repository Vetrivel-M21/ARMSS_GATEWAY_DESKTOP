import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/device_auth/device_account_binding_service.dart';
import '../../../../core/device_auth/device_identity_service.dart';
import '../../../../core/errors/result.dart';
import '../../data/portal_auth_repository_impl.dart';
import '../../domain/entities/portal_session.dart';
import '../../domain/repositories/portal_auth_repository.dart';

final portalAuthRepositoryProvider = Provider<PortalAuthRepository>(
  (ref) => PortalAuthRepositoryImpl(),
);

const _tokenPrefsKey = 'portal_auth_token';
const _fallbackDeviceIdPrefsKey = 'armss_device_id';
const _fallbackMachineFingerprintPrefsKey = 'portal_fallback_machine_fingerprint';

/// Holds the logged-in portal user's session (separate from the app's local
/// ledger login) and persists just the token locally, so re-opening the app
/// doesn't require logging into the portals again. On every build, the
/// stored token is revalidated against the backend (via `/me`) so grants an
/// admin changed since last login take effect immediately.
class PortalSessionController extends AsyncNotifier<PortalSession?> {
  @override
  Future<PortalSession?> build() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenPrefsKey);
    if (token == null) return null;

    final result = await ref.read(portalAuthRepositoryProvider).me(token);
    if (result.isSuccess) {
      final session = result.valueOrNull;
      if (session != null) {
        // Auto-migration for existing users: if device is not yet bound to an account,
        // bind it immediately to this active session user without disrupting them.
        final isAdmin = session.role == 'admin' || session.username.toLowerCase() == 'admin';
        if (!isAdmin) {
          final bindingService = ref.read(deviceAccountBindingServiceProvider);
          final bound = await bindingService.getBoundAccount();
          if (bound == null && session.userId != null) {
            await bindingService.bindAccount(
              userId: session.userId!,
              username: session.username,
              email: session.email,
            );
          }
        }
      }
      return session;
    }

    await prefs.remove(_tokenPrefsKey);
    return null;
  }

  Future<void> refreshSession() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenPrefsKey);
    if (token == null) {
      state = const AsyncData(null);
      return;
    }
    final result = await ref.read(portalAuthRepositoryProvider).me(token);
    if (result.isSuccess) {
      state = AsyncData(result.valueOrNull);
    }
  }

  Future<String> _getOrCreateFallbackUuid(
    SharedPreferences prefs,
    String key, {
    String prefix = '',
  }) async {
    final existing = prefs.getString(key);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final uuid =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    final value = '$prefix$uuid';
    await prefs.setString(key, value);
    return value;
  }

  Future<String> _resolveDeviceIdSafe(SharedPreferences prefs) async {
    try {
      final id = await DeviceIdentityService().getDeviceId().timeout(
        const Duration(seconds: 2),
      );
      if (id.isNotEmpty) return id;
    } catch (_) {
      // Fall back to a persistent locally saved UUID on timeout or error.
    }
    return _getOrCreateFallbackUuid(
      prefs,
      _fallbackDeviceIdPrefsKey,
      prefix: 'dev_',
    );
  }

  Future<String> _resolveMachineFingerprintSafe(SharedPreferences prefs) async {
    try {
      final hostname = await Future<String>(
        () => Platform.localHostname,
      ).timeout(const Duration(seconds: 2));
      if (hostname.isNotEmpty) return hostname;
    } catch (_) {
      // Fall back to a persistent locally saved UUID on timeout or error.
    }
    return _getOrCreateFallbackUuid(prefs, _fallbackMachineFingerprintPrefsKey);
  }

  Future<Result<void>> login({
    required String identifier,
    required String password,
  }) async {
    final bindingService = ref.read(deviceAccountBindingServiceProvider);
    final prefs = await SharedPreferences.getInstance();
    final deviceId = await _resolveDeviceIdSafe(prefs);
    final machineFingerprint = await _resolveMachineFingerprintSafe(prefs);

    // Authenticate with server - the server is the authoritative source for device locking
    final result = await ref
        .read(portalAuthRepositoryProvider)
        .login(
          identifier: identifier,
          password: password,
          deviceId: deviceId,
          machineFingerprint: machineFingerprint,
        );
    final session = result.valueOrNull;
    if (session == null) return Failure(result.errorOrNull!);

    final isAdmin = session.role == 'admin' || session.username.toLowerCase() == 'admin';

    // On successful login, update/bind device installation to this account (exempt admin)
    if (!isAdmin && session.userId != null) {
      await bindingService.bindAccount(
        userId: session.userId!,
        username: session.username,
        email: session.email,
      );
    }

    await prefs.setString(_tokenPrefsKey, session.token);
    state = AsyncData(session);

    return const Success(null);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenPrefsKey);
    state = const AsyncData(null);
  }
}

final portalSessionControllerProvider =
    AsyncNotifierProvider<PortalSessionController, PortalSession?>(
      PortalSessionController.new,
    );
