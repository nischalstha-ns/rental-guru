/// Common form validators used across screens.
class Validators {
  Validators._();

  static String? Function(String?) get email =>
      _compose(<String? Function(String?)>[
        _required('Email is required'),
        _matches(RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$'),
            'Please enter a valid email address'),
      ]);

  static String? Function(String?) get password =>
      _compose(<String? Function(String?)>[
        _required('Password is required'),
        _minLength(10, 'Password must be at least 10 characters'),
        (String? value) => (value != null && value.length > 128)
            ? 'Password must be at most 128 characters'
            : null,
      ]);

  /// Confirm-password validator bound to the current password value.
  static String? Function(String?) confirmPasswordFor(String password) =>
      (String? value) => value != password ? 'Passwords do not match' : null;

  static String? Function(String?) get fullName =>
      _compose(<String? Function(String?)>[
        _required('Full name is required'),
        _minLength(2, 'Name must be at least 2 characters'),
        (String? value) => (value != null && value.trim().length > 255)
            ? 'Name is too long'
            : null,
      ]);

  static String? Function(String?) get phone =>
      _compose(<String? Function(String?)>[
        _required('Phone number is required'),
        _matches(
            RegExp(r'^[\d\s+()-]{7,20}$'), 'Please enter a valid phone number'),
      ]);

  static String? Function(String?) get positiveNumber => (String? value) {
        if (value == null || value.isEmpty) return null;
        final num = double.tryParse(value);
        if (num == null || num <= 0) {
          return 'Please enter a valid positive number';
        }
        return null;
      };

  static String? Function(String?) get nonEmpty =>
      _required('This field is required');

  /// Required text with a DB column length cap.
  static String? Function(String?) boundedText(int max, String label) =>
      (String? value) {
        final v = (value ?? '').trim();
        if (v.isEmpty) return '$label is required';
        if (v.length > max) return '$label must be $max characters or fewer';
        return null;
      };

  /// Money amount in (0, 100000000] — the DB guard cap for rent.
  static String? Function(String?) get rentAmount => (String? value) {
        final amount = num.tryParse((value ?? '').trim());
        if (amount == null || !amount.isFinite || amount <= 0) {
          return 'Enter rent above 0';
        }
        if (amount > 100000000) return 'Rent must be Rs 10,00,00,000 or less';
        return null;
      };

  /// Optional money amount in [0, 100000000] — deposit fields.
  static String? Function(String?) get depositAmount => (String? value) {
        if (value == null || value.trim().isEmpty) return null;
        final amount = num.tryParse(value.trim());
        if (amount == null || !amount.isFinite || amount < 0) {
          return 'Enter 0 or more';
        }
        if (amount > 100000000) {
          return 'Deposit must be Rs 10,00,00,000 or less';
        }
        return null;
      };

  static String? Function(String?) _required(String message) =>
      (String? value) {
        if (value == null || value.trim().isEmpty) return message;
        return null;
      };

  static String? Function(String?) _minLength(int length, String message) =>
      (String? value) {
        if (value == null || value.length < length) return message;
        return null;
      };

  static String? Function(String?) _matches(RegExp regex, String message) =>
      (String? value) {
        if (value == null || !regex.hasMatch(value)) return message;
        return null;
      };

  static String? Function(String?) _compose(
      List<String? Function(String?)> validators) {
    return (String? value) {
      for (final validator in validators) {
        final error = validator(value);
        if (error != null) return error;
      }
      return null;
    };
  }
}
