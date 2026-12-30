import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';

/// Outcome of a successful sign-up request.
///
/// [confirmationRequired] means Supabase created the account but returned no
/// session because the user must confirm their email first — the UI must
/// show a "check your email" screen instead of navigating to a dashboard.
enum SignUpOutcome { signedIn, confirmationRequired }

abstract class AuthRepository {
  Future<Result<void, Failure>> signIn(String email, String password);
  Future<Result<SignUpOutcome, Failure>> signUp({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required String confirmPassword,
    required String role,
  });
  Future<void> signOut();
  Future<Result<void, Failure>> sendPasswordResetEmail(String email);
  Future<Result<void, Failure>> updatePassword(String newPassword);
  Future<Result<Map<String, dynamic>, Failure>> getCurrentProfile();
}
