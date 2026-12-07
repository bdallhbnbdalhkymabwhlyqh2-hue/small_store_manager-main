/// Shared validation rules for authentication inputs.
class AuthInputValidation {
  const AuthInputValidation._();

  /// Supabase's default minimum password length.
  static const int minimumPasswordLength = 6;

  static final RegExp _emailPattern = RegExp(
    r"^[^@\s]+@[^@\s]+\.[^@\s]+$",
  );

  static bool isValidEmail(String email) => _emailPattern.hasMatch(email.trim());
}

/// The signed-in identity projected from Supabase Auth.
///
/// Only non-sensitive identity fields are stored. The password is never part of
/// this model, and no credential material is ever persisted locally.
class AuthUser {
  const AuthUser({required this.id, this.phone, this.name});

  /// Server-side identifier.
  final String id;

  /// Supabase Auth phone number, normally in E.164 form.
  final String? phone;

  /// Display name.
  final String? name;

  @override
  String toString() => 'AuthUser(id: $id, phone: $phone)';
}
