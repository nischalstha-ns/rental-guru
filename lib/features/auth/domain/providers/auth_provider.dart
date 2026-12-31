import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Hide Supabase's own AuthState so it does not clash with ours below.
import 'package:supabase_flutter/supabase_flutter.dart'
    hide AuthException, AuthState;

import '../../../../app/router/route_names.dart';
import '../../../../core/codes/user_code.dart';
import '../../../../core/config/environment_config.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../repositories/auth_repository.dart';

/// Signed-in user plus the profile fields the router/UI gate on.
///
/// [profileError] is a plain-language message set when the user is signed in
/// but their profile row could not be loaded/created (e.g. the database
/// tables have not been applied yet). The user stays signed in with the
/// least-privileged tenant defaults instead of being bounced to login or
/// stuck on the splash screen; screens may surface [profileError] as a
/// banner. [isPasswordRecovery] is true while a password-recovery session
/// (from a reset email link) must finish on the reset-password screen.
class AuthState {
  final User? user;
  final String? role;
  final String? verificationStatus;
  final String? accountStatus;
  final String? profileError;
  final String? userCode;
  final bool isPasswordRecovery;

  const AuthState({
    this.user,
    this.role,
    this.verificationStatus,
    this.accountStatus,
    this.profileError,
    this.userCode,
    this.isPasswordRecovery = false,
  });

  bool get isSignedIn => user != null;

  /// Where this state should land: reset screen during password recovery,
  /// account-status when suspended, login when signed out, otherwise the
  /// dashboard for the user's role.
  String get homeRoute {
    if (user == null) return RouteName.login;
    if (isPasswordRecovery) return RouteName.resetPassword;
    if (accountStatus == 'suspended' || accountStatus == 'pending_review') {
      return RouteName.accountStatus;
    }
    return RouteName.homeForRole(role);
  }
}

/// Roles a user may pick for themselves. `admin` is deliberately absent:
/// it can only ever come from an existing profile row in the database.
const _selfSelectableRoles = {'tenant', 'landlord', 'property_manager'};

String _safeRole(Object? role) =>
    role is String && _selfSelectableRoles.contains(role) ? role : 'tenant';

const _databaseSetupMessage =
    'Database setup incomplete. You are signed in, but your profile data '
    'is not available yet. Please ask the app owner to finish setting up '
    'the database, then sign in again.';

const _profileLoadMessage =
    'We could not load your profile. You are signed in with basic access; '
    'please check your connection and try again later.';

bool _isMissingTable(PostgrestException e) =>
    e.code == 'PGRST205' || // PostgREST: table not in schema cache
    e.code == '42P01' || // Postgres: undefined_table
    e.message.contains('Could not find the table');

/// Default profile values taken from the auth user's metadata.
/// The role is sanitised so a crafted metadata value can never yield admin.
Map<String, dynamic> _defaultProfile(User user) {
  final metadata = user.userMetadata ?? const <String, dynamic>{};
  final fullName = metadata['full_name'] ?? metadata['name'];
  final phone = metadata['phone'];
  return {
    'id': user.id,
    'full_name': fullName is String ? fullName : '',
    'phone': phone is String && phone.isNotEmpty ? phone : null,
    'role': _safeRole(metadata['role']),
    'verification_status': 'not_submitted',
    'account_status': 'active',
  };
}

AuthState _stateFromProfile(
  User user,
  Map<String, dynamic> profile, {
  required bool isPasswordRecovery,
  String? profileError,
}) {
  final role = profile['role'];
  return AuthState(
    user: user,
    role: role is String && role.isNotEmpty ? role : 'tenant',
    verificationStatus:
        profile['verification_status'] as String? ?? 'not_submitted',
    accountStatus: profile['account_status'] as String? ?? 'active',
    userCode: UserCode.forUser(user.id,
        role: role is String ? role : 'tenant',
        stored: profile['user_code'] as String?),
    profileError: profileError,
    isPasswordRecovery: isPasswordRecovery,
  );
}

/// Signed-in state with tenant defaults when the profile cannot be used.
AuthState _fallbackState(
  User user, {
  required bool isPasswordRecovery,
  required String profileError,
}) =>
    _stateFromProfile(
      user,
      _defaultProfile(user)..['role'] = 'tenant',
      isPasswordRecovery: isPasswordRecovery,
      profileError: profileError,
    );

/// Create the missing profile row from user metadata and return it.
/// Returns null (with the reason in [onError]) if creation fails.
Future<Map<String, dynamic>?> _createProfile(
  User user, {
  required void Function(String message) onError,
}) async {
  try {
    final created = await SupabaseService.client
        .from('profiles')
        .insert(_defaultProfile(user))
        .select()
        .maybeSingle();
    return created ?? _defaultProfile(user);
  } on PostgrestException catch (e) {
    if (e.code == '23505') {
      // Row appeared meanwhile (signup trigger / concurrent login): refetch.
      try {
        return await SupabaseService.client
            .from('profiles')
            .select()
            .eq('id', user.id)
            .maybeSingle();
      } catch (_) {
        onError(_profileLoadMessage);
        return null;
      }
    }
    onError(_isMissingTable(e) ? _databaseSetupMessage : _profileLoadMessage);
    return null;
  } catch (_) {
    onError(_profileLoadMessage);
    return null;
  }
}

/// Build an [AuthState] for [user], never throwing: a missing profile row
/// is auto-created from metadata, a missing table or any other profile
/// error yields a signed-in tenant-default state with [AuthState.profileError]
/// set to a plain-language message.
Future<AuthState> _loadAuthState(
  User? user, {
  required bool isPasswordRecovery,
}) async {
  if (user == null) return const AuthState();
  try {
    final profile = await SupabaseService.client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    if (profile != null) {
      return _stateFromProfile(user, profile,
          isPasswordRecovery: isPasswordRecovery);
    }
    // No profile row yet (e.g. account created before the signup trigger
    // existed, or email confirmation finished after sign-up).
    String? createError;
    final created = await _createProfile(user, onError: (m) => createError = m);
    if (created != null) {
      return _stateFromProfile(user, created,
          isPasswordRecovery: isPasswordRecovery);
    }
    return _fallbackState(user,
        isPasswordRecovery: isPasswordRecovery,
        profileError: createError ?? _profileLoadMessage);
  } on PostgrestException catch (e) {
    if (e.code == 'PGRST116') {
      // Defensive: single-row fetch found no row — same auto-create path.
      String? createError;
      final created =
          await _createProfile(user, onError: (m) => createError = m);
      if (created != null) {
        return _stateFromProfile(user, created,
            isPasswordRecovery: isPasswordRecovery);
      }
      return _fallbackState(user,
          isPasswordRecovery: isPasswordRecovery,
          profileError: createError ?? _profileLoadMessage);
    }
    return _fallbackState(
      user,
      isPasswordRecovery: isPasswordRecovery,
      profileError:
          _isMissingTable(e) ? _databaseSetupMessage : _profileLoadMessage,
    );
  } catch (_) {
    return _fallbackState(user,
        isPasswordRecovery: isPasswordRecovery,
        profileError: _profileLoadMessage);
  }
}

/// Live auth state: the initial session first, then every
/// `onAuthStateChange` event (sign-in, sign-out, password recovery, …).
///
/// This replaces the old one-shot FutureProvider whose cached signed-out
/// value bounced users back to login after a successful sign-in. The
/// stream itself never errors — profile problems are reported through
/// [AuthState.profileError] instead.
final authStateProvider = StreamProvider<AuthState>((ref) {
  final controller = StreamController<AuthState>();
  var generation = 0;
  // Seed the recovery flag from the reset-link URL so the very first
  // state already routes to the reset screen; the passwordRecovery
  // event (replayed on subscribe) confirms it right after.
  var isPasswordRecovery = kIsWeb &&
      SupabaseService.currentSession != null &&
      Uri.base.toString().contains('type=recovery');
  String? lastEventKey;

  Future<void> emit(Session? session) async {
    final gen = ++generation;
    final state = await _loadAuthState(
      session?.user,
      isPasswordRecovery: isPasswordRecovery && session != null,
    );
    // Drop stale results: a newer event (e.g. sign-out) superseded this one
    // while its profile fetch was in flight.
    if (!controller.isClosed && gen == generation) {
      controller.add(state);
    }
  }

  // Initial session (restored from storage / recovery link) first.
  final initialSession = SupabaseService.currentSession;
  lastEventKey = 'initial:${initialSession?.user.id}';
  unawaited(emit(initialSession));

  final subscription = SupabaseService.onAuthStateChange.listen(
    (data) {
      final event = data.event;
      if (event == AuthChangeEvent.passwordRecovery) {
        isPasswordRecovery = true;
      } else if (event == AuthChangeEvent.signedOut) {
        isPasswordRecovery = false;
      }
      // A token refresh does not change who is signed in or their profile;
      // re-emitting would only refetch the profile and rebuild the app.
      if (event == AuthChangeEvent.tokenRefreshed) return;
      // onAuthStateChange replays the initial session on subscribe; the
      // explicit initial emit above already covers it.
      final key = '${event.name}:${data.session?.user.id}:'
          '${data.session?.accessToken}';
      if (event == AuthChangeEvent.initialSession &&
          data.session?.user.id == initialSession?.user.id) {
        return;
      }
      if (key == lastEventKey) return;
      lastEventKey = key;
      unawaited(emit(data.session));
    },
    onError: (Object error, StackTrace stackTrace) {
      // Never let the auth stream die: fall back to the current session
      // (or signed-out) with a plain-language profile error if signed in.
      final session = SupabaseService.currentSession;
      if (session == null) {
        isPasswordRecovery = false;
        unawaited(emit(null));
      } else if (!controller.isClosed) {
        generation++;
        controller.add(_fallbackState(
          session.user,
          isPasswordRecovery: isPasswordRecovery,
          profileError: _profileLoadMessage,
        ));
      }
    },
  );

  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
});

class AuthRepositoryImpl implements AuthRepository {
  @override
  Future<Result<void, Failure>> signIn(String email, String password) async {
    try {
      await SupabaseService.auth
          .signInWithPassword(password: password, email: email.trim());
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  @override
  Future<Result<SignUpOutcome, Failure>> signUp({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required String confirmPassword,
    required String role,
  }) async {
    if (password != confirmPassword) {
      return Result.failure(
          Failure.validation({'confirmPassword': 'Passwords do not match'}));
    }
    try {
      final safeRole = _safeRole(role);
      final res = await SupabaseService.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: EnvironmentConfig.emailConfirmationRedirectUrl,
        data: {'full_name': fullName, 'phone': phone, 'role': safeRole},
      );
      if (res.user == null) {
        return Result.failure(const Failure.auth('Registration failed.'));
      }
      if (res.session == null) {
        // Email confirmation is required: no session yet, so no profile
        // write is possible (RLS) and no dashboard navigation may happen.
        // The profile is created by the DB trigger, or auto-created on
        // first sign-in by authStateProvider.
        return const Result.success(SignUpOutcome.confirmationRequired);
      }
      try {
        // Insert-only: never overwrite an existing profile (the signup
        // trigger may already have created it, possibly with a status
        // an admin set). ignoreDuplicates makes this a no-op then.
        await SupabaseService.client.from('profiles').upsert({
          'id': res.user!.id,
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'role': safeRole,
          'verification_status': 'not_submitted',
          'account_status': 'active',
        }, onConflict: 'id', ignoreDuplicates: true);
      } catch (_) {
        // The auth account exists and the user is signed in; a profile
        // write failure (e.g. tables not applied yet) must not report the
        // whole registration as failed. authStateProvider auto-creates the
        // row or surfaces a plain profileError.
      }
      return const Result.success(SignUpOutcome.signedIn);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  @override
  Future<void> signOut() async => SupabaseService.auth.signOut();

  @override
  Future<Result<void, Failure>> sendPasswordResetEmail(String email) async {
    try {
      await SupabaseService.auth.resetPasswordForEmail(
        email.trim(),
        // Land on the reset screen (hash routing), not the site root.
        // The owner must allow-list this URL in Supabase Auth settings.
        redirectTo: EnvironmentConfig.passwordResetRedirectUrl,
      );
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  @override
  Future<Result<void, Failure>> updatePassword(String newPassword) async {
    if (newPassword.length < 10 || newPassword.length > 128) {
      return Result.failure(const Failure.validation(
          {'password': 'Password must be 10-128 characters'}));
    }
    try {
      await SupabaseService.auth
          .updateUser(UserAttributes(password: newPassword));
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  @override
  Future<Result<Map<String, dynamic>, Failure>> getCurrentProfile() async {
    try {
      final user = SupabaseService.currentUser;
      if (user == null) {
        return Result.failure(const Failure.auth('Not authenticated'));
      }
      final profile = await SupabaseService.client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();
      if (profile != null) return Result.success(profile);
      String? createError;
      final created =
          await _createProfile(user, onError: (m) => createError = m);
      if (created != null) return Result.success(created);
      return Result.failure(
          Failure.database(createError ?? _profileLoadMessage));
    } on PostgrestException catch (e) {
      return Result.failure(Failure.database(
        _isMissingTable(e) ? _databaseSetupMessage : _profileLoadMessage,
        code: e.code,
      ));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(),
);
