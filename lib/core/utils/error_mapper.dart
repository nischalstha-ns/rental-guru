import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:supabase_flutter/supabase_flutter.dart' as gotrue;

import '../errors/exceptions.dart';
import '../errors/failure.dart';

/// Maps low-level errors into user-friendly [Failure] objects and plain
/// messages. Web-safe: no `dart:io` (SocketException does not exist on web,
/// so connectivity failures are detected by name/message instead).
class ErrorMapper {
  const ErrorMapper._();

  /// Shown when the Supabase tables were never created (PostgREST PGRST205).
  static const String databaseSetupMessage =
      'Database setup incomplete — owner must run SQL setup';

  static const String _genericMessage =
      'Something went wrong. Please try again.';

  /// True when [error] means a database table is missing (PGRST205 /
  /// "Could not find the table ..."), i.e. the SQL setup was not run.
  static bool isMissingTable(Object? error) {
    if (error == null) return false;
    if (error is PostgrestException) {
      return error.code == 'PGRST205' ||
          error.code == '42P01' ||
          error.message.contains('Could not find the table');
    }
    if (error is Failure) {
      return switch (error) {
        DatabaseFailure(:final message, :final code) => code == 'PGRST205' ||
            code == '42P01' ||
            message.contains('Could not find the table') ||
            message == databaseSetupMessage,
        _ => false,
      };
    }
    final text = error.toString();
    return text.contains('PGRST205') ||
        text.contains('Could not find the table');
  }

  /// Plain-language message for any error or [Failure], safe to show in UI.
  /// Never returns a raw exception/`Failure.toString()`.
  static String friendly(Object? error) {
    if (error == null) return _genericMessage;
    if (isMissingTable(error)) return databaseSetupMessage;
    if (error is Failure) return _failureMessage(error);
    if (error is String) {
      return error.trim().isEmpty ? _genericMessage : error;
    }
    return _failureMessage(mapError(error));
  }

  static String _failureMessage(Failure failure) {
    return switch (failure) {
      AuthFailure(:final message) => _clean(message),
      PermissionFailure(:final message) => _clean(message),
      UploadFailure(:final message) => _clean(message),
      NetworkFailure(:final message) => _clean(message),
      NotFoundFailure(:final message) => _clean(message),
      UnknownFailure(:final message) => _clean(message),
      DatabaseFailure(:final message, :final code) => (code == 'PGRST205' ||
              code == '42P01' ||
              message.contains('Could not find the table'))
          ? databaseSetupMessage
          : _clean(message),
      ValidationFailure(:final fieldErrors) => fieldErrors.values.isEmpty
          ? 'Please check the details you entered and try again.'
          : fieldErrors.values.first,
      _ => _genericMessage,
    };
  }

  /// Drops technical-looking text instead of leaking it to the user.
  static String _clean(String message) {
    final text = message.trim();
    if (text.isEmpty) return _genericMessage;
    final lower = text.toLowerCase();
    const technical = [
      'postgrestexception',
      'authexception',
      'storageexception',
      'socketexception',
      'pgrst',
      'relation "',
      'does not exist',
      'violates row-level security',
      'duplicate key value',
      'null value in column',
      'invalid input syntax',
      'exception:',
    ];
    if (technical.any(lower.contains)) return _genericMessage;
    return text;
  }

  static bool _isNetworkError(Object error) {
    // dart:io's SocketException is unavailable on web; match by name/text.
    final text = '${error.runtimeType} $error';
    return text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('Connection refused') ||
        text.contains('Connection reset') ||
        text.contains('Network is unreachable') ||
        text.contains('ClientException') ||
        text.contains('XMLHttpRequest error');
  }

  /// Converts any thrown error into a [Failure] with a friendly message.
  static Failure mapError(Object error, [StackTrace? stack]) {
    if (error is Failure) return error;
    if (isMissingTable(error)) {
      return const Failure.database(databaseSetupMessage, code: 'PGRST205');
    }
    if (_isNetworkError(error)) {
      return const Failure.network(
          'No internet connection. Please check your network and try again.');
    }
    if (error is PostgrestException) return _mapPostgrest(error);
    if (error is gotrue.AuthException) return _mapAuth(error);
    if (error is StorageException) return _mapStorage(error);
    if (error is AppException) return _fromAppException(error);
    return const Failure.unknown(_genericMessage);
  }

  static Failure _mapPostgrest(PostgrestException e) {
    switch (e.code) {
      case 'PGRST205': // table not in schema cache — SQL setup not run
      case '42P01': // undefined table
        return const Failure.database(databaseSetupMessage, code: 'PGRST205');
      case 'PGRST116': // no rows for .single()
        return const Failure.notFound('We could not find that item.');
      case '23505': // unique violation
        return const Failure.validation(
            {'form': 'This already exists. Please check and try again.'});
      case '23503': // foreign key violation
        return const Failure.permission(
            'A linked record was not found. Please refresh and try again.');
      case '23502': // not-null violation
      case '22P02': // invalid input syntax
        return const Failure.validation(
            {'form': 'Please check the details you entered and try again.'});
      case '42501': // insufficient privilege / RLS
      case 'PGRST201': // denied by RLS
        return const Failure.permission(
            'You do not have permission to perform this action.');
      default:
        return Failure.database(
            'Could not load or save data. Please try again.',
            code: e.code);
    }
  }

  static Failure _mapAuth(gotrue.AuthException e) {
    switch (e.message) {
      case 'Invalid login credentials':
      case 'Invalid credentials':
        return const Failure.auth(
            'Invalid email or password. Please try again.');
      case 'Email not confirmed':
        return const Failure.auth(
            'Please verify your email address before signing in.');
      case 'User not found':
        // Do not reveal whether an email is registered.
        return const Failure.auth(
            'Invalid email or password. Please try again.');
      case 'User already registered':
        return const Failure.auth(
            'Registration could not be completed. If you already have '
            'an account, try signing in or resetting your password.');
      case 'Password should be at least 6 characters':
        return const Failure.auth(
            'Password is too short. Use at least 10 characters.');
      case 'Invalid API key':
        return const Failure.unknown(
            'Authentication service unavailable. Please contact support.');
      default:
        // Rate-limit messages from GoTrue are already plain English.
        if (e.message.toLowerCase().contains('rate limit') ||
            e.message.toLowerCase().contains('too many requests')) {
          return const Failure.auth(
              'Too many attempts. Please wait a moment and try again.');
        }
        return const Failure.auth(
            'Authentication failed. Please check your details and try again.');
    }
  }

  static Failure _mapStorage(StorageException e) {
    final statusCode = int.tryParse(e.statusCode ?? '');
    switch (statusCode) {
      case 403:
        return const Failure.permission(
            'You do not have permission to upload this file.');
      case 404:
        return const Failure.notFound(
            'File storage is not set up yet. Please contact the owner.');
      case 413:
        return const Failure.upload(
            'File exceeds the maximum allowed size of 10 MB.');
      default:
        return const Failure.upload(
            'Could not upload the file. Please try again.');
    }
  }

  static Failure _fromAppException(AppException e) {
    return switch (e) {
      AuthException() => Failure.auth(_clean(e.message)),
      PermissionException() => Failure.permission(_clean(e.message)),
      UploadException() => Failure.upload(_clean(e.message)),
      NetworkException() => Failure.network(_clean(e.message)),
      NotFoundException() => Failure.notFound(_clean(e.message)),
      ValidationException(fieldErrors: final fields) when fields != null =>
        Failure.validation(fields),
      DatabaseException(code: final code) =>
        Failure.database(_clean(e.message), code: code),
      _ => Failure.unknown(_clean(e.message)),
    };
  }
}
