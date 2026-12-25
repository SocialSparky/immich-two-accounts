import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/services/second_account.service.dart';
import 'package:immich_mobile/infrastructure/repositories/second_account.repository.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';

final secondAccountRepositoryProvider = Provider((ref) => SecondAccountRepository(ref.watch(driftProvider)));

final secondAccountServiceProvider = Provider(
  (ref) => SecondAccountService(ref.watch(secondAccountRepositoryProvider)),
);

final secondAccountProvider = StreamProvider<SecondAccount?>(
  (ref) => ref.watch(secondAccountRepositoryProvider).watch(),
);
