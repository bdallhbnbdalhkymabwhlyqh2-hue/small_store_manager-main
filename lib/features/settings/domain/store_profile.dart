/// Optional store identity shown on printed invoices and reports.
///
/// The application never invented a store name, address, or phone in earlier
/// releases, so every field is optional and blank by default. When a field is
/// empty it is simply omitted from the printed header rather than replaced with
/// a placeholder, so a document never claims information the store has not
/// provided.
class StoreProfile {
  static const int maxNameLength = 80;
  static const int maxPhoneLength = 24;
  static const int maxAddressLength = 200;

  const StoreProfile({this.name = '', this.phone = '', this.address = ''});

  /// A blank profile: nothing is printed beyond the document title.
  static const StoreProfile empty = StoreProfile();

  /// Trading name of the store.
  final String name;

  /// Contact phone number.
  final String phone;

  /// Postal or street address.
  final String address;

  /// Whether any identity field has been configured.
  bool get hasAnyIdentity =>
      name.trim().isNotEmpty ||
      phone.trim().isNotEmpty ||
      address.trim().isNotEmpty;

  /// Returns a copy with the given fields replaced.
  StoreProfile copyWith({String? name, String? phone, String? address}) {
    return StoreProfile(
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
    );
  }

  /// Serialises to a plain map for local storage.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'phone': phone,
    'address': address,
  };

  /// Parses a stored map, tolerating missing keys.
  static StoreProfile fromJson(Object? raw) {
    if (raw is! Map) return StoreProfile.empty;
    String str(Object? v) => v is String ? v : '';
    return StoreProfile(
      name: str(raw['name']),
      phone: str(raw['phone']),
      address: str(raw['address']),
    );
  }

  /// Validates the optional store name without inventing a value.
  static String? validateName(String? value) =>
      (value?.trim().length ?? 0) > maxNameLength
      ? 'اسم المتجر طويل جداً'
      : null;

  /// Validates an optional phone number in the app's accepted display format.
  static String? validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.length > maxPhoneLength ||
        (phone.isNotEmpty &&
            !RegExp(r'^\+?[0-9\s().-]{7,24}$').hasMatch(phone))) {
      return 'أدخل رقم هاتف صحيحاً';
    }
    return null;
  }

  /// Validates the optional postal or street address.
  static String? validateAddress(String? value) =>
      (value?.trim().length ?? 0) > maxAddressLength
      ? 'العنوان طويل جداً'
      : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StoreProfile &&
          other.name == name &&
          other.phone == phone &&
          other.address == address;

  @override
  int get hashCode => Object.hash(name, phone, address);

  @override
  String toString() => 'StoreProfile(name: $name)';
}
