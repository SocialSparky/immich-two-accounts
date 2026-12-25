import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';

final secureStorageRepositoryProvider = Provider((ref) => const SecureStorageRepository(FlutterSecureStorage()));

class SecureStorageRepository {
  final FlutterSecureStorage _secureStorage;

  const SecureStorageRepository(this._secureStorage);

  Future<String?> read(String key) {
    return _secureStorage.read(key: AccountRegistryRepository.scopedKey(key));
  }

  Future<void> write(String key, String value) {
    return _secureStorage.write(key: AccountRegistryRepository.scopedKey(key), value: value);
  }

  Future<void> delete(String key) {
    return _secureStorage.delete(key: AccountRegistryRepository.scopedKey(key));
  }
}
