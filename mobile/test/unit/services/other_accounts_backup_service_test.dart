import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/domain/services/other_accounts_backup.service.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';
import 'package:worker_manager/worker_manager.dart' show Cancelable;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late List<int> started;
  late Map<int, Completer<bool?>> runs;
  late OtherAccountsBackupService sut;

  Cancelable<bool?> run(DeviceAccount account) {
    started.add(account.slot);
    final completer = runs[account.slot] = Completer<bool?>();
    return Cancelable(
      completer: completer,
      onCancel: () {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );
  }

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 50));

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    directory = await Directory.systemTemp.createTemp('accounts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => directory.path,
    );
    started = [];
    runs = {};
    sut = OtherAccountsBackupService(runner: run);
    await AccountRegistryRepository.update(
      (_) => AccountRegistry(
        activeSlot: 1,
        accounts: [
          for (var slot = 0; slot < 3; slot++)
            DeviceAccount(slot: slot, userId: 'id-$slot', name: 'User $slot', email: '$slot@example.com'),
        ],
      ),
    );
    await AccountRegistryRepository.open(null);
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    AccountRegistryRepository.currentSlot = 0;
    await directory.delete(recursive: true);
  });

  test('backs up every account but the open one, one after the other', () async {
    final result = sut.start();
    await settle();
    expect(started, [0]);

    runs[0]!.complete(false);
    await settle();
    expect(started, [0, 2]);

    runs[2]!.complete(false);
    expect(await result, isFalse);
  });

  test('goes on with the next account when one fails', () async {
    final result = sut.start();
    await settle();
    runs[0]!.complete(true);
    await settle();
    runs[2]!.complete(false);
    expect(await result, isTrue);
  });

  test('does not start a second run next to a running one', () async {
    final results = Future.wait([sut.start(), sut.start()]);
    await settle();
    runs[0]!.complete(false);
    await settle();
    runs[2]!.complete(false);
    expect(await results, [false, false]);
    expect(started, [0, 2]);
  });

  test('starts over after it was stopped', () async {
    unawaited(sut.start());
    await settle();
    sut.stop();
    unawaited(sut.start());
    await settle();
    expect(started, [0, 0]);
  });

  test('stays stopped when it was stopped while waiting for the previous run', () async {
    unawaited(sut.start());
    await settle();
    sut.stop();
    final second = sut.start();
    sut.stop();
    expect(await second, isTrue);
    expect(started, [0]);
  });

  test('does nothing on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await sut.start(), isFalse);
    expect(started, isEmpty);
  });
}
