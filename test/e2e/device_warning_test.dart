// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The warning that one of your devices is not verified
// (lib/gruppechat/device_warning.dart): the chat list shows it when you sign
// in on another phone, and it never covers the message field: opening a chat
// closes it, and while a chat is open (after a reload in a chat in the web
// app) it waits until you are back in the chat list.

import 'dart:io';

import 'package:fluffychat/gruppechat/device_warning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

const _warningText = 'En av dine enheter er ikke verifisert';

/// Stands in for the chat page, which tells the warning when it opens and
/// closes (ChatController.initState and dispose in lib/pages/chat/chat.dart).
class _OpenChat extends StatefulWidget {
  const _OpenChat();

  @override
  State<_OpenChat> createState() => _OpenChatState();
}

class _OpenChatState extends State<_OpenChat> {
  @override
  void initState() {
    super.initState();
    gruppechatChatOpened();
  }

  @override
  void dispose() {
    gruppechatChatClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Align(alignment: Alignment.bottomCenter, child: TextField()),
  );
}

void main() {
  group('Unverified device warning', skip: skipWithoutTestServer, () {
    late Client dora;
    late String doraUsername;
    late String doraPassword;

    setUpAll(() async {
      // Widget tests block the network; these talk to the test server
      HttpOverrides.global = null;
      final alice = await logIn('alice');
      (dora, doraPassword) = await signUpNewAccount(alice, 'dora');
      doraUsername = dora.userID!.localpart!;
    });
    tearDownAll(logOutEveryone);

    test('dora signs in on a second phone, and her first phone has an '
        'unverified device to warn about', () async {
      await dora.userDeviceKeysLoading;
      expect(gruppechatHasUnverifiedDevice(dora), isFalse);

      final secondPhone = await logIn(doraUsername, password: doraPassword);
      await eventually(
        'dora\'s first phone sees the second one',
        () => gruppechatHasUnverifiedDevice(dora),
      );
      expect(secondPhone.deviceID, isNot(dora.deviceID));
    });

    Future<BuildContext> chatList(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      return context;
    }

    void showWarning(BuildContext context) => gruppechatShowDeviceWarning(
      ScaffoldMessenger.of(context),
      (onVisible) => SnackBar(
        onVisible: onVisible,
        duration: const Duration(seconds: 15),
        showCloseIcon: true,
        content: const Text(_warningText),
      ),
    );

    testWidgets('the warning goes away when dora opens a chat', (tester) async {
      final context = await chatList(tester);
      showWarning(context);
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsOneWidget);

      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const _OpenChat()));
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a warning still waiting behind another message closes as '
        'soon as it shows', (tester) async {
      final context = await chatList(tester);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Noko anna'),
        ),
      );
      showWarning(context);
      await tester.pumpAndSettle();
      expect(find.text('Noko anna'), findsOneWidget);
      expect(find.text(_warningText), findsNothing);

      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const _OpenChat()));
      await tester.pumpAndSettle();
      // The other message runs out; the warning then closes as it shows
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsNothing);
      // Long before its own 15 seconds are up
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(_warningText), findsNothing);
    });

    testWidgets('after a reload in a chat, the warning waits until dora is '
        'back in the chat list', (tester) async {
      // The web app starts in the chat, and the first sync comes after
      final context = await chatList(tester);
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const _OpenChat()));
      await tester.pumpAndSettle();
      showWarning(context);
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsNothing);
      expect(find.byType(TextField), findsOneWidget);

      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsOneWidget);

      gruppechatCloseDeviceWarning();
      await tester.pumpAndSettle();
      expect(find.text(_warningText), findsNothing);
    });

    testWidgets('closing it when there is no warning does nothing', (
      tester,
    ) async {
      await chatList(tester);
      gruppechatCloseDeviceWarning();
      gruppechatCloseDeviceWarning();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
