import 'dart:math';

/// Creates an offline-safe identifier with a readable entity prefix.
///
/// The UUID portion comes from a cryptographically secure random source, so
/// records created on different devices do not depend on their clocks or a
/// shared server sequence.
String newLocalId(String prefix) {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  final hex = bytes.map((int byte) => byte.toRadixString(16).padLeft(2, '0'));
  final compact = hex.join();
  final uuid =
      '${compact.substring(0, 8)}-'
      '${compact.substring(8, 12)}-'
      '${compact.substring(12, 16)}-'
      '${compact.substring(16, 20)}-'
      '${compact.substring(20)}';
  return '$prefix-$uuid';
}

/// Creates a compact, offline-safe reference with 128 bits of randomness.
///
/// Crockford Base32 avoids visually ambiguous characters while retaining the
/// same collision resistance as [newLocalId].
String newLocalReference(String prefix) {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return '$prefix-${_encodeCrockfordBase32(bytes)}';
}

/// Compacts a UUID into a stable Base32 reference, preserving all its bits.
String compactUuidReference(String prefix, String uuid) {
  final compact = uuid.replaceAll('-', '');
  if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(compact)) {
    return '$prefix-$uuid';
  }
  final bytes = <int>[
    for (var index = 0; index < compact.length; index += 2)
      int.parse(compact.substring(index, index + 2), radix: 16),
  ];
  return '$prefix-${_encodeCrockfordBase32(bytes)}';
}

String _encodeCrockfordBase32(List<int> bytes) {
  const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  final encoded = StringBuffer();
  var buffer = 0;
  var availableBits = 0;

  for (final byte in bytes) {
    buffer = (buffer << 8) | byte;
    availableBits += 8;
    while (availableBits >= 5) {
      availableBits -= 5;
      encoded.write(alphabet[(buffer >> availableBits) & 0x1f]);
    }
    buffer &= (1 << availableBits) - 1;
  }

  if (availableBits > 0) {
    encoded.write(alphabet[(buffer << (5 - availableBits)) & 0x1f]);
  }
  return encoded.toString();
}
