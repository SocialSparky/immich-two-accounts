import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores the accounts in a file, as it has to be read before the database of an account can be opened
abstract final class AccountRegistryRepository {
  static int _currentSlot = 0;

  /// The slot this isolate has open. Differs from the active slot while another account is backed up.
  static int get currentSlot => _currentSlot;

  static Future<void> _pendingUpdate = Future.value();

  static Future<int> open(int? slot) async => _currentSlot = slot ?? (await load()).activeSlot;

  static String databaseName([int? slot]) => _scoped('immich', slot ?? _currentSlot);

  /// Keeps values that are stored outside of the database apart per account
  static String scopedKey(String key) => _scoped(key, _currentSlot);

  static String _scoped(String name, int slot) => slot == 0 ? name : '${name}_account_$slot';

  static Future<AccountRegistry> load() async {
    final file = await _file();
    try {
      return AccountRegistry.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } on PathNotFoundException {
      return const AccountRegistry();
    } catch (error, stack) {
      Logger('AccountRegistryRepository').severe('Failed to read the accounts', error, stack);
      return const AccountRegistry();
    }
  }

  static Future<AccountRegistry> update(AccountRegistry Function(AccountRegistry registry) change) {
    final update = _pendingUpdate.then((_) async {
      final registry = change(await load());
      final file = await _file();
      // Renaming replaces the file at once, so it is never half written
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(registry.toJson()), flush: true);
      await temporary.rename(file.path);
      return registry;
    });
    _pendingUpdate = update.then((_) {}, onError: (_) {});
    return update;
  }

  static Future<File> _file() async =>
      File(p.join((await getApplicationDocumentsDirectory()).path, 'immich_accounts.json'));

  @visibleForTesting
  static set currentSlot(int slot) => _currentSlot = slot;
}
