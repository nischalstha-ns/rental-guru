import 'package:freezed_annotation/freezed_annotation.dart';

part 'failure.freezed.dart';

/// Sealed representation of all possible failure outcomes.
/// Used as the error type in Result-pattern repositories.
@freezed
class Failure with _$Failure {
  const factory Failure.auth(String message) = AuthFailure;
  const factory Failure.permission(String message) = PermissionFailure;
  const factory Failure.upload(String message) = UploadFailure;
  const factory Failure.network(String message) = NetworkFailure;
  const factory Failure.notFound(String message) = NotFoundFailure;
  const factory Failure.validation(Map<String, String> fieldErrors) =
      ValidationFailure;
  const factory Failure.database(String message, {String? code}) =
      DatabaseFailure;
  const factory Failure.unknown(String message) = UnknownFailure;
}

/// Plain-language message safe to show to the user.
///
/// Use `failure.message` in the UI instead of `failure.toString()`, which
/// leaks the freezed variant name (e.g. `Failure.auth(message: ...)`).
extension FailureMessage on Failure {
  String get message => when(
        auth: (message) => message,
        permission: (message) => message,
        upload: (message) => message,
        network: (message) => message,
        notFound: (message) => message,
        validation: (fieldErrors) => fieldErrors.values.isEmpty
            ? 'Please check the form and try again.'
            : fieldErrors.values.join('\n'),
        database: (message, _) => message,
        unknown: (message) => message,
      );
}
