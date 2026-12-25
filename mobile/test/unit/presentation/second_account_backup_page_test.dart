import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/services/local_album.service.dart';
import 'package:immich_mobile/domain/services/second_account.service.dart';
import 'package:immich_mobile/infrastructure/repositories/second_account.repository.dart';
import 'package:immich_mobile/presentation/pages/second_account_backup.page.dart';
import 'package:immich_mobile/providers/backup/backup_album.provider.dart';
import 'package:immich_mobile/providers/backup/second_account.provider.dart';
import 'package:mocktail/mocktail.dart';

import 'presentation_context.dart';

class _MockService extends Mock implements SecondAccountService {}

class _MockRepository extends Mock implements SecondAccountRepository {}

class _MockAlbumService extends Mock implements LocalAlbumService {}

const _account = SecondAccount(
  userId: 'user-2',
  email: 'second@immich.app',
  name: 'Second User',
  accessToken: 'token',
  albumIds: {'work'},
);

void main() {
  late PresentationContext context;
  late _MockService service;
  late _MockRepository repository;

  setUp(() async {
    context = await PresentationContext.create();
    service = _MockService();
    repository = _MockRepository();
  });
  tearDown(() async => await context.dispose());

  Future<void> pumpPage(WidgetTester tester, SecondAccount? account) async {
    final albumService = _MockAlbumService();
    when(() => albumService.getAll(sortBy: any(named: 'sortBy'))).thenAnswer(
      (_) async => [
        LocalAlbum(id: 'work', name: 'Work', updatedAt: DateTime(2026), assetCount: 12),
        LocalAlbum(id: 'camera', name: 'Camera', updatedAt: DateTime(2026), assetCount: 340),
      ],
    );
    when(repository.get).thenAnswer((_) async => account);
    await tester.pumpTestWidget(
      context,
      const SecondAccountBackupPage(),
      overrides: [
        secondAccountProvider.overrideWith((ref) => Stream.value(account)),
        secondAccountServiceProvider.overrideWithValue(service),
        secondAccountRepositoryProvider.overrideWithValue(repository),
        backupAlbumProvider.overrideWith((ref) => BackupAlbumNotifier(albumService)),
      ],
    );
  }

  testWidgets('signs in with the entered email and password', (tester) async {
    when(() => service.login(any(), any())).thenAnswer((_) async => _account);
    await pumpPage(tester, null);

    await tester.enterText(find.byType(TextFormField).first, 'second@immich.app');
    await tester.enterText(find.byType(TextFormField).last, 'password');
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();

    verify(() => service.login('second@immich.app', 'password')).called(1);
  });

  testWidgets('offers to sign in again when the session has expired', (tester) async {
    await pumpPage(tester, _account.copyWith(needsLogin: true));

    expect(find.text('second@immich.app'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('shows which albums are backed up and toggles them', (tester) async {
    when(() => service.setAlbumSelected(any(), any())).thenAnswer((_) async {});
    await pumpPage(tester, _account);

    final tiles = tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile));
    expect(tiles.map((tile) => tile.value), [false, true]);

    await tester.tap(find.text('Camera'));
    await tester.tap(find.text('Work'));

    verify(() => service.setAlbumSelected('camera', true)).called(1);
    verify(() => service.setAlbumSelected('work', false)).called(1);
  });

  testWidgets('only removes the account after confirming', (tester) async {
    when(service.logout).thenAnswer((_) async {});
    await pumpPage(tester, _account);

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    verifyNever(service.logout);

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign Out').last);
    await tester.pumpAndSettle();
    verify(service.logout).called(1);
  });
}
