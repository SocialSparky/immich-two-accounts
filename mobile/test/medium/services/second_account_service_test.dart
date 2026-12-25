import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/domain/services/second_account.service.dart';
import 'package:immich_mobile/domain/services/store.service.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/infrastructure/repositories/network.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/second_account.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/store.repository.dart';
import 'package:immich_mobile/utils/option.dart';
import 'package:openapi/api.dart';

import '../repository_context.dart';

const _account = SecondAccount(userId: 'user-2', email: 'two@immich.app', name: 'Two', accessToken: 'token-2');

void main() {
  late MediumRepositoryContext ctx;
  late SecondAccountRepository repository;
  late SecondAccountService sut;
  late List<http.Request> requests;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    ctx = MediumRepositoryContext();
    await StoreService.init(storeRepository: StoreRepository(ctx.db), listenUpdates: false);
    await Store.put(StoreKey.serverEndpoint, 'http://immich.test/api');
    repository = SecondAccountRepository(ctx.db);
    sut = SecondAccountService(repository);
    requests = [];
  });

  tearDown(() async {
    await Store.dispose();
    await ctx.dispose();
  });

  void serve(http.Response Function(http.Request request) handler) {
    NetworkRepository.client = MockClient((request) async {
      requests.add(request);
      return handler(request);
    });
  }

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  /// Answers the upload check as if the server only had [existing] checksums
  http.Response uploadCheck(http.Request request, Set<String> existing) => json({
    'results': [
      for (final asset in (jsonDecode(request.body) as Map)['assets'] as List)
        {
          'id': asset['id'],
          'action': existing.contains(asset['checksum']) ? 'reject' : 'accept',
          if (existing.contains(asset['checksum'])) 'reason': 'duplicate',
        },
    ],
  });

  http.Response login(String userId) => json({
    'accessToken': 'new-token',
    'isAdmin': false,
    'isOnboarded': true,
    'name': 'Two',
    'profileImagePath': '',
    'shouldChangePassword': false,
    'userEmail': 'two@immich.app',
    'userId': userId,
  }, 201);

  group('getBackup', () {
    test('returns null without asking the server when there is no account', () async {
      serve((_) => fail('no request expected'));
      expect(await sut.getBackup(), isNull);
    });

    test('only offers assets of the selected albums that the second account is missing', () async {
      final main = await ctx.newUser();
      final selected = await ctx.newLocalAlbum();
      final other = await ctx.newLocalAlbum();
      // On the main account already, which must not keep it from the second account
      final remote = await ctx.newRemoteAsset(ownerId: main.id);
      final missing = await ctx.newLocalAsset(checksum: remote.checksum);
      final uploaded = await ctx.newLocalAsset();
      final unhashed = await ctx.newLocalAsset(checksumOption: const Option.none());
      final notSelected = await ctx.newLocalAsset();
      for (final asset in [missing, uploaded, unhashed]) {
        await ctx.newLocalAlbumAsset(albumId: selected.id, assetId: asset.id);
      }
      await ctx.newLocalAlbumAsset(albumId: other.id, assetId: notSelected.id);
      await repository.save(_account.copyWith(albumIds: {selected.id}));
      serve((request) => uploadCheck(request, {uploaded.checksum!}));

      final result = await sut.getBackup();

      expect(result!.candidates.map((asset) => asset.id), [missing.id]);
      expect((result.total, result.remainder), (3, 2));
      expect(requests.single.headers['x-immich-user-token'], 'token-2');
      expect(requests.single.headers[kSeparateSessionHeader], 'true');
    });

    test('asks to sign in again when the session has ended', () async {
      final album = await ctx.newLocalAlbum();
      final asset = await ctx.newLocalAsset();
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: asset.id);
      await repository.save(_account.copyWith(albumIds: {album.id}));
      serve((_) => json({'message': 'Invalid user token'}, 401));

      expect(await sut.getBackup(), isNull);
      expect((await repository.get())!.needsLogin, isTrue);

      expect(await sut.getBackup(), isNull);
      expect(requests, hasLength(1));
    });
  });

  group('login', () {
    test('keeps the main session apart and the selected albums when signing in again', () async {
      await repository.save(_account.copyWith(albumIds: {'album'}, needsLogin: true));
      serve((_) => login('user-2'));

      await sut.login('two@immich.app', 'password');

      final account = await repository.get();
      expect((account!.accessToken, account.needsLogin), ('new-token', false));
      expect(account.albumIds, {'album'});
      expect(requests.single.headers[kSeparateSessionHeader], 'true');
    });

    test('does not carry the selected albums over to a different account', () async {
      await repository.save(_account.copyWith(albumIds: {'album'}));
      serve((_) => login('user-3'));

      await sut.login('three@immich.app', 'password');

      expect((await repository.get())!.albumIds, isEmpty);
    });

    test('saves nothing when the password is wrong', () async {
      serve((_) => json({'message': 'Incorrect email or password'}, 401));

      await expectLater(sut.login('two@immich.app', 'nope'), throwsA(isA<ApiException>()));
      expect(await repository.get(), isNull);
    });
  });

  test('logout forgets the account even when the server cannot be reached', () async {
    await repository.save(_account);
    serve((_) => throw http.ClientException('offline'));

    await sut.logout();

    expect(await repository.get(), isNull);
    expect(requests.single.url.path, '/api/auth/logout');
  });

  test('selects and deselects albums', () async {
    await repository.save(_account);

    await sut.setAlbumSelected('a', true);
    await sut.setAlbumSelected('b', true);
    await sut.setAlbumSelected('a', false);

    expect((await repository.get())!.albumIds, {'b'});
  });
}
