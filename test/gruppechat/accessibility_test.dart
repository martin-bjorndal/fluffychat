// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/gruppechat/accessibility.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../utils/test_client.dart';

void main() {
  late Client client;
  late Room room;
  late L10n nb;

  setUpAll(() async {
    client = await prepareTestClient(loggedIn: true);
    room = Room(id: '!room:example.invalid', client: client);
    nb = await L10n.delegate.load(const Locale('nb'));
  });

  const alice = '@alice:example.invalid';

  Event message(
    Map<String, Object?> content, {
    String? sender,
    String type = EventTypes.Message,
    DateTime? at,
  }) => Event(
    content: content,
    type: type,
    eventId: '\$${content.hashCode}',
    senderId: sender ?? alice,
    originServerTs: at ?? DateTime(2026, 12, 7, 12),
    room: room,
  );

  group('new messages are read out to screen readers', () {
    test('as "sender: text", once each, at most one every few seconds', () {
      var now = DateTime(2026, 12, 7, 12);
      final said = <String>[];
      final announcer = GruppechatMessageAnnouncer(
        announce: (text) async => said.add(text),
        now: () => now,
      );
      expect(
        announcer.announce(eventId: r'$1', sender: 'Alice', body: 'Hei!'),
        'Alice: Hei!',
      );
      // The same message again, as after a redraw, says nothing
      expect(
        announcer.announce(eventId: r'$1', sender: 'Alice', body: 'Hei!'),
        isNull,
      );
      // A burst right after is skipped
      now = now.add(const Duration(seconds: 1));
      expect(
        announcer.announce(eventId: r'$2', sender: 'Bob', body: 'Hallo'),
        isNull,
      );
      now = now.add(const Duration(seconds: 3));
      expect(
        announcer.announce(eventId: r'$3', sender: 'Bob', body: 'Er du der?'),
        'Bob: Er du der?',
      );
      expect(said, ['Alice: Hei!', 'Bob: Er du der?']);
    });

    test('long messages are cut short and whitespace is tidied', () {
      expect(gruppechatAnnouncementText('A', ' to\n\nlinjer '), 'A: to linjer');
      final long = gruppechatAnnouncementText('A', 'x' * 500);
      expect(long.length, lessThan(210));
      expect(long, endsWith('…'));
    });

    test('only messages from others that came after the chat opened', () {
      final opened = DateTime(2026, 12, 7, 12);
      final later = opened.add(const Duration(minutes: 1));
      final text = {'msgtype': MessageTypes.Text, 'body': 'Hei'};
      expect(
        gruppechatAnnouncesMessage(message(text, at: later), opened),
        true,
      );
      expect(
        gruppechatAnnouncesMessage(
          message(text, at: later, sender: client.userID),
          opened,
        ),
        false,
      );
      expect(
        gruppechatAnnouncesMessage(
          message(text, at: opened.subtract(const Duration(minutes: 1))),
          opened,
        ),
        false,
      );
      expect(
        gruppechatAnnouncesMessage(
          message({}, at: later, type: EventTypes.Encrypted),
          opened,
        ),
        false,
      );
    });
  });

  test('a message is named by who sent it, when and what it says', () {
    expect(
      gruppechatMessageSemanticsLabel(
        sender: 'Alice',
        time: '12:03',
        body: 'Hei\nder',
      ),
      'Alice, 12:03: Hei der',
    );
    expect(
      gruppechatMessageSemanticsLabel(sender: 'Du', time: '12:03'),
      'Du, 12:03',
    );
  });

  test('the label carries the text only when it has no links', () {
    expect(
      gruppechatTextInLabel(
        message({'msgtype': MessageTypes.Text, 'body': 'Hei'}),
      ),
      true,
    );
    expect(
      gruppechatTextInLabel(
        message({'msgtype': MessageTypes.Text, 'body': 'Se https://x.no'}),
      ),
      false,
    );
    expect(
      gruppechatTextInLabel(
        message({'msgtype': MessageTypes.Image, 'body': 'IMG_1.jpg'}),
      ),
      false,
    );
  });

  test('pictures get a text alternative, not a file name', () {
    String label(Map<String, Object?> content, {bool gif = false}) =>
        gruppechatImageLabel(
          l10n: nb,
          event: message(content),
          sender: 'Alice',
          isGif: gif,
          captionShown: false,
        );
    expect(
      label({'msgtype': MessageTypes.Image, 'body': 'IMG_1234.jpg'}),
      'Bilde fra Alice',
    );
    expect(
      label({'msgtype': MessageTypes.Image, 'body': 'katt.gif'}, gif: true),
      'GIF fra Alice',
    );
    expect(
      label({
        'msgtype': MessageTypes.Image,
        'body': 'Dancing cat',
        'filename': 'giphy.gif',
      }, gif: true),
      'GIF fra Alice: Dancing cat',
    );
    expect(
      gruppechatImageLabel(
        l10n: nb,
        event: message({'msgtype': MessageTypes.Image, 'body': 'Hytta'}),
        sender: 'Alice',
        isGif: false,
        captionShown: true,
      ),
      'Bilde fra Alice',
    );
  });

  test('a reaction says its count and whether you reacted', () {
    expect(
      gruppechatReactionLabel(
        l10n: nb,
        reaction: '👍',
        count: 3,
        reacted: true,
      ),
      '👍, 3, du har reagert',
    );
    expect(
      gruppechatReactionLabel(
        l10n: nb,
        reaction: 'mxc://x/y',
        count: 1,
        reacted: false,
      ),
      'Egendefinert reaksjon, 1',
    );
  });

  test('the chat font size setting adds to the phone text size', () {
    const scaler = GruppechatScaledTextScaler(TextScaler.linear(1.5), 1.2);
    expect(scaler.scale(10), closeTo(18, 0.001));
    expect(
      const GruppechatScaledTextScaler(TextScaler.noScaling, 1.2).scale(10),
      closeTo(12, 0.001),
    );
  });

  group('contrast (WCAG 1.4.3, 4.5:1)', () {
    final seeds = <Color>[
      Colors.pink,
      Colors.deepPurple,
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.black,
    ];
    for (final brightness in Brightness.values) {
      for (final seed in seeds) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
        );
        test('a message that could not be sent, $brightness, $seed', () {
          expect(
            gruppechatContrast(scheme.errorContainer, scheme.onErrorContainer),
            greaterThanOrEqualTo(4.5),
          );
        });
        test('the reaction count badge, $brightness, $seed', () {
          expect(
            gruppechatContrast(scheme.primary, scheme.onPrimary),
            greaterThanOrEqualTo(4.5),
          );
        });
        test('time and "(edited)" on a background picture, $brightness, '
            '$seed', () {
          for (final picture in [Colors.black, Colors.white]) {
            final scrim = Color.alphaBlend(
              scheme.surface.withAlpha(GruppechatWallpaperScrim.alpha),
              picture,
            );
            expect(
              gruppechatContrast(scrim, scheme.onSurface),
              greaterThanOrEqualTo(4.5),
            );
          }
        });
      }
    }

    test('the old red bubble did not reach it', () {
      final theme = ThemeData(brightness: Brightness.light);
      expect(
        gruppechatContrast(Colors.redAccent, theme.onBubbleColor),
        lessThan(4.5),
      );
    });
  });

  testWidgets('an avatar that can be tapped is named and works with a '
      'keyboard', (tester) async {
    var taps = 0;
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Avatar(name: 'Alice', client: client, onTap: () => taps++),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(GruppechatTappableCircle)),
      matchesSemantics(
        label: 'Alice',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);
    semantics.dispose();
  });
}
