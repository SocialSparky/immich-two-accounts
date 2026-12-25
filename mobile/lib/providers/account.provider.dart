import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/domain/services/account.service.dart';
import 'package:immich_mobile/domain/services/other_accounts_backup.service.dart';
import 'package:immich_mobile/infrastructure/repositories/account_registry.repository.dart';

final accountServiceProvider = Provider((_) => const AccountService());

final accountRegistryProvider = FutureProvider.autoDispose<AccountRegistry>((_) => AccountRegistryRepository.load());

final otherAccountsBackupProvider = Provider((ref) {
  final service = OtherAccountsBackupService();
  ref.onDispose(service.stop);
  return service;
});
