import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/domain/services/sync_linked_album.service.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/extensions/platform_extensions.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/settings.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/storage.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/infrastructure/cancel.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/providers/infrastructure/storage.provider.dart';
import 'package:immich_mobile/providers/infrastructure/sync.provider.dart';
import 'package:immich_mobile/services/auth.service.dart';
import 'package:immich_mobile/services/foreground_upload.service.dart';
import 'package:immich_mobile/utils/isolate.dart';
import 'package:logging/logging.dart';
import 'package:worker_manager/worker_manager.dart' show Cancelable;

typedef AccountBackupRunner = Cancelable<bool?> Function(DeviceAccount account);

/// Backs up the accounts that are signed in on this device but not open in the app.
///
/// Each one runs in its own isolate with its own database, albums and backup settings.
class OtherAccountsBackupService {
  final AccountBackupRunner _runner;
  final Logger _log = Logger('OtherAccountsBackupService');

  OtherAccountsBackupService({@visibleForTesting this._runner = _runInIsolate});

  Future<bool>? _run;
  Cancelable<bool?>? _current;
  bool _isStopped = false;
  bool _isWanted = false;

  /// Returns whether something is left that should be tried again
  Future<bool> start() async {
    if (!CurrentPlatform.isAndroid) {
      return false;
    }

    _isWanted = true;
    // A stopped run may still be winding down
    while (_run != null) {
      final wasStopped = _isStopped;
      final result = await _run!;
      if (!wasStopped) {
        return result;
      }
    }

    if (!_isWanted) {
      return true;
    }

    _isStopped = false;
    final run = _backupAll();
    _run = run;
    try {
      return await run;
    } finally {
      _run = null;
    }
  }

  void stop() {
    _isWanted = false;
    _isStopped = true;
    _current?.cancel();
  }

  Future<bool> _backupAll() async {
    var needsRetry = false;
    try {
      final registry = await AccountRegistryRepository.load();
      final accounts = registry.accounts.where((a) => a.slot != AccountRegistryRepository.currentSlot);
      for (final account in accounts) {
        if (_isStopped) {
          break;
        }
        _log.info('Backing up account ${account.slot}');
        final backup = _runner(account);
        _current = backup;
        final result = await backup;
        _log.info('Finished the backup of account ${account.slot}, needsRetry: $result');
        needsRetry = needsRetry || (result ?? true);
      }
    } catch (error, stack) {
      if (!_isStopped) {
        _log.severe('Failed to back up the other accounts', error, stack);
      }
      needsRetry = true;
    } finally {
      _current = null;
    }
    return needsRetry;
  }

  static Cancelable<bool?> _runInIsolate(DeviceAccount account) => runInIsolateGentle(
    debugLabel: 'other-account-backup',
    slot: account.slot,
    overrides: () => [
      nativeSyncApiProvider.overrideWithValue(OtherAccountNativeSyncApi()),
      storageRepositoryProvider.overrideWithValue(OtherAccountStorageRepository()),
    ],
    computation: backupCurrentAccount,
  );
}

/// Has its own native counterpart, as starting a sync or hashing cancels the one that is already running there
class OtherAccountNativeSyncApi extends NativeSyncApi {
  OtherAccountNativeSyncApi() : super(messageChannelSuffix: 'otherAccounts');

  /// The checkpoint belongs to the account that is open in the app
  @override
  Future<void> checkpointSync() async {}
}

/// The cached files are shared, and the account that is open in the app may be uploading from them
class OtherAccountStorageRepository extends StorageRepository {
  @override
  Future<void> clearCache() async {}
}

/// Runs a whole backup for the account whose database [ref] has open. Returns whether it should be tried again.
@visibleForTesting
Future<bool> backupCurrentAccount(ProviderContainer ref) async {
  final log = Logger('OtherAccountBackup');
  final cancellation = ref.read(cancellationProvider);
  final backup = SettingsRepository.instance.appConfig.backup;
  final user = Store.tryGet(StoreKey.currentUser);
  if (!backup.enabled || user == null) {
    log.info('Backup is off for account ${AccountRegistryRepository.currentSlot}');
    return false;
  }

  await ref.read(authServiceProvider).setOpenApiServiceEndpoint();
  await ref.read(localSyncServiceProvider).sync(full: true);
  if (cancellation.isCompleted) {
    return true;
  }
  if (!await ref.read(syncStreamServiceProvider).sync()) {
    log.warning('Remote sync did not complete successfully, skipping backup');
    return true;
  }

  var failed = 0;
  Future<void> upload() => ref
      .read(foregroundUploadServiceProvider)
      .uploadCandidates(
        user.id,
        cancellation,
        callbacks: UploadCallbacks(onError: (_, _) => failed += 1),
        useSequentialUpload: true,
      );

  // Don't let a long first hashing hold back the photos that are ready
  final hashing = ref.read(hashServiceProvider).hashAssets();
  var isHashed = true;
  await hashing.timeout(const Duration(minutes: 3), onTimeout: () => isHashed = false);
  await upload();
  if (!isHashed && !cancellation.isCompleted) {
    await hashing;
    await upload();
  }

  if (backup.syncAlbums && !cancellation.isCompleted) {
    await ref.read(syncStreamServiceProvider).sync();
    await ref.read(syncLinkedAlbumServiceProvider).syncLinkedAlbums(user.id, cancellation: cancellation);
  }
  return failed > 0 || cancellation.isCompleted;
}
