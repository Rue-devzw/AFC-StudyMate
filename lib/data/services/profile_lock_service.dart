import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final Provider<ProfileLockService> profileLockServiceProvider = Provider(
  (ref) => ProfileLockService(),
);
final profileUnlockedProvider = StateProvider<bool>((ref) => false);

class ProfileLockService {
  static const _storage = FlutterSecureStorage();
  Future<bool> isLocked(String id) async =>
      await _storage.read(key: 'profile-pin:$id') != null;
  Future<String> _derive(String pin, List<int> salt) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 210000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
    return base64Encode(await key.extractBytes());
  }

  Future<void> setPin(String id, String pin) async {
    if (pin.isEmpty) {
      await _storage.delete(key: 'profile-pin:$id');
      return;
    }
    if (!RegExp(r'^\d{4,12}$').hasMatch(pin)) {
      throw ArgumentError('Use 4–12 digits');
    }
    final random = Random.secure();
    final salt = List.generate(16, (_) => random.nextInt(256));
    await _storage.write(
      key: 'profile-pin:$id',
      value: jsonEncode({'salt': salt, 'hash': await _derive(pin, salt)}),
    );
  }

  Future<bool> unlock(String id, String pin) async {
    final raw = await _storage.read(key: 'profile-pin:$id');
    if (raw == null) return true;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return await _derive(pin, (data['salt'] as List).cast<int>()) ==
        data['hash'];
  }
}
