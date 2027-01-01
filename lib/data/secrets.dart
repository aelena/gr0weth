import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the user's keys in the secure storage of the system, and nowhere else.
abstract interface class Secrets {
  Future<String?> read(String name);

  /// Null takes it away.
  Future<void> write(String name, String? value);
}

class SystemSecrets implements Secrets {
  const SystemSecrets();

  static const _storage = FlutterSecureStorage(
    // The other keychain wants an app signed by a paying developer.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<String?> read(String name) => _storage.read(key: name);

  @override
  Future<void> write(String name, String? value) => value == null
      ? _storage.delete(key: name)
      : _storage.write(key: name, value: value);
}
