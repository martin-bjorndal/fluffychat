// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Wish from 1.1.57 (Tor Helge): a title after your name in the chat. Bob
// writes "Subsea Specialist" in the settings dialog, and alice sees it
// after his name; then he takes it away. How it looks in a real chat on a
// phone can only be judged there.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:fluffychat/gruppechat/user_titles.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('A title after the name', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Client carol;

    setUpAll(() async {
      // Widget tests block the network; these talk to the test server
      HttpOverrides.global = null;
      alice = await logIn('alice');
      bob = await logIn('bob');
      carol = await logIn('carol');
      // Synapse shows profiles to people who share a room
      await directChat(alice, bob);
    });
    tearDownAll(() async {
      await changeUserTitle(bob, null);
      await logOutEveryone();
    });

    // Lets answers that came in reach the widgets, then draws again
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future.delayed(Duration.zero));
      await tester.pump();
      await tester.pump();
    }

    // Bob's name above a message in alice's app, as message.dart draws it
    Widget bobsName({bool showTitle = true}) => MaterialApp(
      home: Scaffold(
        body: SenderNameWithTitle(
          client: alice,
          userId: bob.userID!,
          name: 'Bob',
          showTitle: showTitle,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );

    String shownName(WidgetTester tester) =>
        tester.widget<RichText>(find.byType(RichText)).text.toPlainText();

    testWidgets('someone without a title has none, and no error', (
      tester,
    ) async {
      await tester.runAsync(() async {
        expect(await userTitle(alice, carol.userID!, fresh: true), null);
      });
    });

    testWidgets('a title set by another app that is no text counts as none', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await carol.setProfileField(carol.userID!, userTitleField, {
          userTitleField: 7,
        });
        expect(await userTitle(alice, carol.userID!, fresh: true), null);
        await changeUserTitle(carol, null);
        await expectLater(
          alice.getProfileField(carol.userID!, userTitleField),
          throwsA(isA<MatrixException>()),
        );
      });
    });

    testWidgets('bob writes a title in the settings dialog, and alice sees it '
        'after his name; then he takes it away', (tester) async {
      // Bob's settings: the dialog, as the button under his name opens it
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUserTitleDialog(context, bob),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      // Requests started in the test's fake time get their answers while
      // real time goes by too
      Future<void> wait(bool Function() done) async {
        for (var i = 0; i < 200 && !done(); i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
      }

      // The strings load first
      await wait(() => find.text('open').evaluate().isNotEmpty);
      await tester.tap(find.text('open'));
      await wait(() => find.byType(TextField).evaluate().isNotEmpty);
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Subsea Specialist ');
      final l10n = L10n.of(tester.element(find.byType(TextField)));
      await tester.tap(find.text(l10n.save));
      // Saved once bob's app has looked up his new title
      await wait(
        () =>
            knownUserTitle(bob, bob.userID!) != null &&
            find.byType(AlertDialog).evaluate().isEmpty &&
            find.byType(LoadingDialog<void>).evaluate().isEmpty,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(knownUserTitle(bob, bob.userID!), 'Subsea Specialist');
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        expect(
          userTitleFromProfile(
            await alice.getProfileField(bob.userID!, userTitleField),
          ),
          'Subsea Specialist',
        );
      });

      // Alice's chat: the title after his name
      await tester.runAsync(() => userTitle(alice, bob.userID!, fresh: true));
      await tester.pumpWidget(bobsName());
      await settle(tester);
      expect(shownName(tester), 'Bob  Subsea Specialist');

      // In a direct chat the name is hidden, and the title isn't shown
      await tester.pumpWidget(bobsName(showTitle: false));
      await settle(tester);
      expect(shownName(tester), 'Bob');

      // Bob takes it away; alice sees that when she looks again
      await tester.pumpWidget(bobsName());
      await settle(tester);
      await tester.runAsync(() async {
        await changeUserTitle(bob, '');
        expect(await userTitle(bob, bob.userID!), null);
        await userTitle(alice, bob.userID!, fresh: true);
      });
      await settle(tester);
      expect(shownName(tester), 'Bob', reason: 'her chat on screen changes');
      // Time-outs of the requests run out without anything left to do
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 10));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
    });
  });
}
