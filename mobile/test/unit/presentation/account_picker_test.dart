import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/pages/common/account_picker.page.dart';

import 'presentation_context.dart';

void main() {
  late PresentationContext context;

  setUp(() async => context = await PresentationContext.create());
  tearDown(() async => await context.dispose());

  testWidgets('lists the accounts and reports the first one tapped', (tester) async {
    final selected = <int>[];
    await tester.pumpTestWidget(
      context,
      AccountPicker(
        accounts: const [
          DeviceAccount(slot: 0, userId: 'a', name: 'Alice', email: 'alice@example.com'),
          DeviceAccount(slot: 1, userId: 'b', name: 'Bob', email: 'bob@example.com'),
        ],
        onSelected: selected.add,
      ),
    );

    expect(find.text('alice@example.com'), findsOneWidget);
    await tester.tap(find.text('bob@example.com'));
    await tester.pump();
    await tester.tap(find.text('alice@example.com'));
    await tester.pump();

    expect(selected, [1]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
