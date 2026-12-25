import 'package:collection/collection.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/infrastructure/repositories/network.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/second_account.repository.dart';
import 'package:logging/logging.dart';
import 'package:openapi/api.dart';

/// What is left to back up to the second account. Assets that are not hashed yet
/// count towards [remainder] but are not part of [candidates].
typedef SecondAccountBackup = ({SecondAccount account, List<LocalAsset> candidates, int total, int remainder});

class SameAccountException implements Exception {
  const SameAccountException();
}

class SecondAccountService {
  static const _checkBatchSize = 2000;
  static const _logoutTimeout = Duration(seconds: 7);

  final SecondAccountRepository _repository;
  final _log = Logger('SecondAccountService');

  SecondAccountService(this._repository);

  /// Signs in without touching the main account's session. Signing in to the same
  /// account again keeps its selected albums.
  Future<SecondAccount> login(String email, String password) async {
    final response = await AuthenticationApi(
      _apiClient({kSeparateSessionHeader: 'true'}),
    ).login(LoginCredentialDto(email: email, password: password));
    if (response == null) {
      throw ApiException(500, 'Empty login response');
    }

    final previous = await _repository.get();
    final account = SecondAccount(
      userId: response.userId,
      email: response.userEmail,
      name: response.name ?? '',
      accessToken: response.accessToken,
      albumIds: previous?.userId == response.userId ? previous!.albumIds : const {},
    );

    if (response.userId == Store.tryGet(StoreKey.currentUser)?.id) {
      await _endSession(account);
      throw const SameAccountException();
    }

    await _repository.save(account);
    return account;
  }

  Future<void> logout() async {
    final account = await _repository.get();
    if (account == null) {
      return;
    }
    await _repository.delete();
    await _endSession(account);
  }

  Future<void> setAlbumSelected(String albumId, bool isSelected) => _repository.update(
    (account) => account.copyWith(
      albumIds: isSelected ? {...account.albumIds, albumId} : ({...account.albumIds}..remove(albumId)),
    ),
  );

  /// Asks the server which assets of the selected albums the second account does not have yet.
  ///
  /// The app only syncs the main account's assets, so there is no local copy to compare against.
  /// Returns null when there is no usable account.
  Future<SecondAccountBackup?> getBackup() async {
    final account = await _repository.get();
    if (account == null || account.needsLogin) {
      return null;
    }

    final assets = await _repository.getAssets(account.albumIds);
    final hashed = assets.where((asset) => asset.checksum != null).toList();
    final api = AssetsApi(_apiClient(account.requestHeaders));
    final candidates = <LocalAsset>[];

    try {
      for (final batch in hashed.slices(_checkBatchSize)) {
        final response = await api.checkBulkUpload(
          AssetBulkUploadCheckDto(
            assets: [for (final asset in batch) AssetBulkUploadCheckItem(id: asset.id, checksum: asset.checksum!)],
          ),
        );
        if (response == null) {
          throw ApiException(500, 'Empty upload check response');
        }
        final missingIds = {
          for (final result in response.results)
            if (result.action == AssetUploadAction.accept) result.id,
        };
        candidates.addAll(batch.where((asset) => missingIds.contains(asset.id)));
      }
    } on ApiException catch (error) {
      if (error.code != 401) {
        rethrow;
      }
      _log.warning('The session of the second account is no longer valid');
      await _repository.update(
        (current) => current.accessToken == account.accessToken ? current.copyWith(needsLogin: true) : current,
      );
      return null;
    }

    return (
      account: account,
      candidates: candidates,
      total: assets.length,
      remainder: candidates.length + assets.length - hashed.length,
    );
  }

  Future<void> _endSession(SecondAccount account) async {
    try {
      await AuthenticationApi(_apiClient(account.requestHeaders)).logout().timeout(_logoutTimeout);
    } catch (error, stack) {
      _log.warning('Failed to end the session of the second account', error, stack);
    }
  }

  ApiClient _apiClient(Map<String, String> headers) {
    final client = ApiClient(basePath: Store.get(StoreKey.serverEndpoint))..client = NetworkRepository.client;
    headers.forEach(client.addDefaultHeader);
    return client;
  }
}
