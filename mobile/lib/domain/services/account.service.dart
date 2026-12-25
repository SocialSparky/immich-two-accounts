import 'package:flutter/services.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/domain/models/settings_key.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/domain/models/user.model.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/network.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/settings.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/services/api.service.dart';

/// Switches the app between the accounts on this device.
///
/// The app only ever has one account open. Switching starts the app again, so nothing of the previous account (open
/// database, running uploads, cached providers) can end up in the next one.
class AccountService {
  static const _channel = MethodChannel('immich/accounts');

  static const _serverUrlKey = 'serverUrl';
  static const List<SettingsKey> _connectionSettings = [
    .networkCustomHeaders,
    .networkAutoEndpointSwitching,
    .networkPreferredWifiName,
    .networkLocalEndpoint,
    .networkExternalEndpointList,
  ];

  const AccountService();

  /// [keepIntent] hands what the app was opened with, e.g. shared photos, to the chosen account
  Future<void> switchTo(int slot, {bool keepIntent = false}) async {
    await AccountRegistryRepository.update((registry) => registry.activate(slot));
    await _restart(keepIntent: keepIntent);
  }

  /// Opens the login page for another account. The current one stays signed in.
  Future<void> addAccount() async {
    final config = SettingsRepository.instance.appConfig;
    final connection = {
      _serverUrlKey: Store.tryGet(StoreKey.serverEndpoint),
      for (final key in _connectionSettings)
        if (config.read(key) case final Object value) key.name: key.encode(value),
    };
    await AccountRegistryRepository.update((registry) => registry.activate(registry.freeSlot, connection: connection));
    await _restart();
  }

  Future<void> showPicker() async {
    await AccountRegistryRepository.update((registry) => registry.askAgain());
    await _restart();
  }

  Future<void> register(UserDto user) async {
    final connection = (await AccountRegistryRepository.load()).connection;
    if (connection != null && connection[_serverUrlKey] == Store.tryGet(StoreKey.serverEndpoint)) {
      // Same server, so it is also reached the same way, e.g. at another address when away from home
      await _applySettings(connection, _connectionSettings);
    }

    final slot = AccountRegistryRepository.currentSlot;
    await AccountRegistryRepository.update(
      (registry) => registry.add(DeviceAccount(slot: slot, userId: user.id, name: user.name, email: user.email)),
    );
  }

  Future<void> unregister() =>
      AccountRegistryRepository.update((registry) => registry.remove(AccountRegistryRepository.currentSlot));

  /// Hands the state that is shared by all accounts to the one that was just opened. Must run before any request.
  Future<void> prepareSession(NativeSyncApi nativeSyncApi) async {
    final registry = await AccountRegistryRepository.load();
    if (registry.isSessionReady || registry.activeSlot != AccountRegistryRepository.currentSlot) {
      return;
    }

    final accessToken = Store.tryGet(StoreKey.accessToken);
    final connection = registry.connection;
    if (accessToken == null && connection != null) {
      if (connection[_serverUrlKey] case final String serverUrl) {
        await Store.put(StoreKey.serverEndpoint, serverUrl);
      }
      // A proxy in front of the server may need these for the login itself
      await _applySettings(connection, const [.networkCustomHeaders]);
    }

    await networkApi.clearCookies();
    await NetworkRepository.setHeaders(ApiService.getRequestHeaders(), ApiService.getServerUrls(), token: accessToken);
    // The checkpoint marks the media the previous account has seen, which says nothing about this one
    await nativeSyncApi.clearSyncCheckpoint();
    await AccountRegistryRepository.update((registry) => registry.sessionReady());
  }

  Future<void> _applySettings(Map<String, String?> connection, List<SettingsKey> keys) async {
    for (final key in keys) {
      if (connection[key.name] case final String value) {
        await SettingsRepository.instance.write(key, key.decode(value));
      }
    }
  }

  Future<void> _restart({bool keepIntent = false}) => _channel.invokeMethod('restart', {'keepIntent': keepIntent});
}
