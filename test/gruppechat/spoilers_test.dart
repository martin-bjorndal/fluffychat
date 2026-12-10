// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Spoilers (lib/gruppechat/spoilers.dart): what makes a message one, the
// «tap to read» label it shows until it is tapped (with nothing of the text
// for the eye, selection or a screen reader), and «Send som spoiler» on the
// long press of the send button. The e2e test (test/e2e/spoilers_test.dart)
// sends and receives them. How it looks on a phone can only be seen there.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/effects.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

Widget app(Widget child) => MaterialApp(
  locale: const Locale('nb'),
  localizationsDelegates: const [
    ...L10n.localizationsDelegates,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: L10n.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  group('a whole message as a spoiler', () {
    test('is one ||…|| with no other || inside', () {
      expect(gruppechatSpoilerParts('||Slutten||'), (
        reason: null,
        text: 'Slutten',
      ));
      expect(gruppechatSpoilerParts('  ||Slutten\n\n- a\n- b||\n'), (
        reason: null,
        text: 'Slutten\n\n- a\n- b',
      ));
      for (final text in ['||a|| og ||b||', 'Sjå ||dette||', '||||', '|| ||']) {
        expect(gruppechatSpoilerParts(text), isNull, reason: text);
      }
    });

    test('«Send som spoiler» hides all of it, | and || too', () {
      for (final text in ['Ola | Kari', 'a || b', 'Sjå ||dette||']) {
        expect(gruppechatSpoilerParts(text, sendAsSpoiler: true), (
          reason: null,
          text: text,
        ), reason: text);
      }
      expect(gruppechatSpoilerParts('||x||', sendAsSpoiler: true), (
        reason: null,
        text: 'x',
      ));
      expect(gruppechatSpoilerParts('  ', sendAsSpoiler: true), isNull);
    });

    test('takes plain words before a first | as the reason', () {
      expect(gruppechatSpoilerParts('||Film|Slutten||'), (
        reason: 'Film',
        text: 'Slutten',
      ));
      // A | on a later line, after markdown or before nothing is text
      for (final text in ['||a\nb|c||', '||**Ola** vann|x||', '||Film| ||']) {
        expect(gruppechatSpoilerParts(text)?.reason, isNull, reason: text);
      }
    });

    test('wraps all its HTML, or its escaped text', () {
      expect(
        gruppechatSpoilerHtml('<p>a</p><ul><li>b</li></ul>', 'x'),
        '<span data-mx-spoiler><p>a</p><ul><li>b</li></ul></span>',
      );
      expect(
        gruppechatSpoilerHtml(null, 'a < b\nc', reason: 'Film "X"'),
        '<span data-mx-spoiler="Film &quot;X&quot;">a &lt; b<br/>c</span>',
      );
    });
  });

  group('in the chat', () {
    late Room room;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      final client = await prepareTestClient();
      room = Room(id: '!chat:example.invalid', client: client);
    });

    Widget message(String html) => app(
      HtmlMessage(
        html: html,
        room: room,
        fontSize: 14,
        linkStyle: const TextStyle(color: Colors.blue),
        onOpen: (_) {},
      ),
    );

    testWidgets('shows a label to tap, and the text once tapped', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        message('Sjå: <span data-mx-spoiler>Snape drep Dumbledore</span>'),
      );
      await tester.pumpAndSettle();
      final secret = find.textContaining('Dumbledore', findRichText: true);
      expect(secret, findsNothing);
      expect(
        find.textContaining('trykk for å lese', findRichText: true),
        findsOneWidget,
      );
      // A screen reader hears the label, as a button, and not the text
      expect(
        find.bySemanticsLabel(RegExp('Spoiler.*trykk for å lese')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Dumbledore')), findsNothing);

      await tester.tap(find.byKey(const Key('spoiler_closed')));
      await tester.pumpAndSettle();
      expect(secret, findsOneWidget);

      // A second tap hides it again
      await tester.tap(find.byKey(const Key('spoiler_open')));
      await tester.pumpAndSettle();
      expect(secret, findsNothing);
      semantics.dispose();
    });

    testWidgets('shows the reason the sender gave', (tester) async {
      await tester.pumpWidget(
        message('<span data-mx-spoiler="Filmen">Det var ein draum</span>'),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Spoiler: Filmen', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('draum', findRichText: true), findsNothing);
    });

    testWidgets('hides a list and code inside it', (tester) async {
      await tester.pumpWidget(
        message(
          gruppechatSpoilerHtml(
            '<p>Slik endar det:</p><ul><li>Ho vinn</li></ul>'
                '<pre><code>1234</code></pre>',
            '',
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final word in ['endar', 'vinn', '1234']) {
        expect(find.textContaining(word, findRichText: true), findsNothing);
      }
      await tester.tap(find.byKey(const Key('spoiler_closed')));
      await tester.pumpAndSettle();
      for (final word in ['endar', 'vinn', '1234']) {
        expect(
          find.textContaining(word, findRichText: true),
          findsWidgets,
          reason: word,
        );
      }
    });
  });

  testWidgets('a long press on send offers «Send som spoiler»', (tester) async {
    GruppechatSendStyle? picked;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await gruppechatPickSendStyle(context),
            child: const Text('send'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('send'));
    await tester.pumpAndSettle();
    expect(find.text('Send som spoiler'), findsOneWidget);
    await tester.tap(find.byKey(const Key('send_as_spoiler')));
    await tester.pumpAndSettle();
    expect(picked, (effect: null, spoiler: true));
  });

  // A long press on the send button itself, as on a phone: its «Send» tooltip
  // took the press, so «Send som spoiler» never came up (1.1.58)
  testWidgets(
    'a long press on the send button opens «Send som spoiler»',
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
    (tester) async {
      var sent = 0;
      GruppechatSendStyle? picked;
      await tester.pumpWidget(
        app(
          Center(
            child: Builder(
              builder: (context) => GruppechatSendButton(
                onSend: () => sent++,
                onSendStyle: () async =>
                    picked = await gruppechatPickSendStyle(context),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(const Key('send_button')));
      await tester.pumpAndSettle();
      expect(find.text('Send som spoiler'), findsOneWidget);
      await tester.tap(find.byKey(const Key('send_as_spoiler')));
      await tester.pumpAndSettle();
      expect(picked, (effect: null, spoiler: true));
      expect(sent, 0);
      // A tap still just sends
      await tester.tap(find.byKey(const Key('send_button')));
      await tester.pumpAndSettle();
      expect(sent, 1);
      // A screen reader names it and has the long press too
      final semantics = tester.ensureSemantics();
      picked = null;
      tester.semantics.longPress(find.semantics.byLabel('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Send som spoiler'), findsOneWidget);
      await tester.tap(find.byKey(const Key('send_as_spoiler')));
      await tester.pumpAndSettle();
      expect(picked, (effect: null, spoiler: true));
      tester.semantics.tap(find.semantics.byLabel('Send'));
      await tester.pumpAndSettle();
      expect(sent, 2);
      semantics.dispose();
    },
  );
}
