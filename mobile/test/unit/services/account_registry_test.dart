import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';

const _alice = DeviceAccount(slot: 0, userId: 'alice-id', name: 'Alice', email: 'alice@example.com');
const _bob = DeviceAccount(slot: 1, userId: 'bob-id', name: 'Bob', email: 'bob@example.com');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AccountRegistry', () {
    test('does not ask with a single account', () {
      expect(const AccountRegistry().needsChoice, isFalse);
      expect(const AccountRegistry(accounts: [_alice]).needsChoice, isFalse);
    });

    test('asks with several accounts', () {
      expect(const AccountRegistry(accounts: [_alice, _bob]).needsChoice, isTrue);
    });

    test('asks when adding an account was abandoned', () {
      final registry = const AccountRegistry(accounts: [_alice]).activate(1).askAgain();
      expect(registry.needsChoice, isTrue);
      expect(registry.otherAccounts, [_alice]);
    });

    test('opens a chosen account once without asking, with the session still to be prepared', () {
      final registry = const AccountRegistry(accounts: [_alice, _bob]).activate(1);
      expect(registry.activeSlot, 1);
      expect(registry.needsChoice, isFalse);
      expect(registry.isSessionReady, isFalse);
      expect(registry.askAgain().needsChoice, isTrue);
      expect(registry.sessionReady().isSessionReady, isTrue);
    });

    test('keeps an unprepared session unprepared when the same account is chosen again', () {
      expect(const AccountRegistry(accounts: [_alice, _bob]).activate(0).isSessionReady, isTrue);
      expect(const AccountRegistry(accounts: [_alice, _bob]).activate(1).activate(1).isSessionReady, isFalse);
    });

    test('reuses the slot of a removed account', () {
      const registry = AccountRegistry(accounts: [_alice, _bob]);
      expect(registry.freeSlot, 2);
      expect(registry.remove(0).freeSlot, 0);
      expect(registry.remove(0).accounts, [_bob]);
    });

    test('keeps the connection of an account that is being added until it has signed in', () {
      final registry = const AccountRegistry(accounts: [_alice])
          .activate(1, connection: {'serverUrl': 'http://s'})
          .askAgain()
          .sessionReady()
          // The app cleans up the slot as part of opening the login page
          .remove(1);
      expect(registry.connection, {'serverUrl': 'http://s'});
      expect(registry.add(_bob).connection, isNull);
    });

    test('replaces the account of a slot', () {
      const renamed = DeviceAccount(slot: 0, userId: 'alice-id', name: 'Alice B', email: 'alice@example.com');
      expect(const AccountRegistry(accounts: [_alice, _bob]).add(renamed).accounts, [renamed, _bob]);
    });
  });

  group('AccountRegistryRepository', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('accounts');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => directory.path,
      );
    });

    tearDown(() async {
      AccountRegistryRepository.currentSlot = 0;
      await directory.delete(recursive: true);
    });

    test('starts with the first slot, which keeps the names of a single account app', () async {
      expect(await AccountRegistryRepository.open(null), 0);
      expect(AccountRegistryRepository.databaseName(), 'immich');
      expect(AccountRegistryRepository.scopedKey('pin'), 'pin');
    });

    test('keeps the data of another slot apart', () async {
      await AccountRegistryRepository.update((registry) => registry.activate(1));
      expect(await AccountRegistryRepository.open(null), 1);
      expect(AccountRegistryRepository.databaseName(), 'immich_account_1');
      expect(AccountRegistryRepository.scopedKey('pin'), 'pin_account_1');
      expect(await AccountRegistryRepository.open(0), 0);
      expect(AccountRegistryRepository.databaseName(), 'immich');
    });

    test('stores every update made at the same time', () async {
      await Future.wait([
        AccountRegistryRepository.update((registry) => registry.add(_alice)),
        AccountRegistryRepository.update((registry) => registry.add(_bob)),
        AccountRegistryRepository.update((registry) => registry.activate(1, connection: {'serverUrl': 'http://s'})),
      ]);

      final registry = await AccountRegistryRepository.load();
      expect(registry.accounts, [_alice, _bob]);
      expect(registry.activeSlot, 1);
      expect(registry.connection, {'serverUrl': 'http://s'});
      expect(jsonDecode(jsonEncode(registry.toJson())), registry.toJson());
    });
  });
}
