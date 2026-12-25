import 'package:drift/drift.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/local/asset.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/infrastructure/repositories/store.repository.dart';

/// Reads the account from the database rather than the Store cache, as the cache is
/// not refreshed in the background isolates that hash and upload assets.
class SecondAccountRepository {
  final Drift _db;
  final StoreRepository _storeRepository;

  SecondAccountRepository(this._db) : _storeRepository = StoreRepository(_db);

  Future<SecondAccount?> get() async {
    final row = await (_db.storeEntity.select()..where((row) => row.id.equals(StoreKey.secondAccount.id)))
        .getSingleOrNull();
    final value = row?.stringValue;
    return value == null ? null : SecondAccount.fromJson(value);
  }

  Stream<SecondAccount?> watch() => _storeRepository
      .watch(StoreKey.secondAccount)
      .map((value) => value == null ? null : SecondAccount.fromJson(value));

  Future<void> save(SecondAccount account) => _storeRepository.upsert(StoreKey.secondAccount, account.toJson());

  Future<void> update(SecondAccount Function(SecondAccount account) change) => _db.transaction(() async {
    final account = await get();
    if (account != null) {
      await save(change(account));
    }
  });

  Future<void> delete() => _storeRepository.deleteValue(StoreKey.secondAccount);

  /// All uploadable assets in the given albums, newest first. Includes the ones that are not hashed yet.
  Future<List<LocalAsset>> getAssets(Set<String> albumIds) {
    final query = _db.localAssetEntity.select()
      ..where(
        (asset) =>
            asset.unsupported.equals(false) &
            existsQuery(
              _db.localAlbumAssetEntity.selectOnly()
                ..addColumns([_db.localAlbumAssetEntity.assetId])
                ..where(
                  _db.localAlbumAssetEntity.albumId.isIn(albumIds) &
                      _db.localAlbumAssetEntity.assetId.equalsExp(asset.id),
                ),
            ),
      )
      ..orderBy([(asset) => OrderingTerm.desc(asset.createdAt)]);
    return query.map((asset) => asset.toDto()).get();
  }
}
