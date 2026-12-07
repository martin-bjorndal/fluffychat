// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/background_picker.dart';
import 'package:fluffychat/gruppechat/group_widgets.dart';
import 'package:fluffychat/gruppechat/sign_up_page.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: L10n.localizationsDelegates,
  supportedLocales: L10n.supportedLocales,
  home: home,
);

void main() {
  late Client client;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = await prepareTestClient();
  });

  testWidgets('signing up asks people to confirm they are 18 or older', (
    tester,
  ) async {
    await tester.pumpWidget(_app(GruppechatSignUpPage(client: client)));
    await tester.pumpAndSettle();
    final l10n = L10n.of(tester.element(find.byType(Scaffold).first));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'frank');
    await tester.enterText(fields.at(1), 'a long password');
    await tester.enterText(fields.at(2), 'code');
    final signUpButton = find.widgetWithText(
      ElevatedButton,
      l10n.createNewAccount,
    );
    await tester.ensureVisible(signUpButton);
    await tester.tap(signUpButton);
    await tester.pumpAndSettle();
    // Nothing is sent before the box is ticked
    expect(find.text(l10n.gruppechatMustBeAdult), findsOneWidget);

    await tester.ensureVisible(find.text(l10n.gruppechatConfirmAdult));
    await tester.tap(find.text(l10n.gruppechatConfirmAdult));
    await tester.pumpAndSettle();
    expect(find.text(l10n.gruppechatMustBeAdult), findsNothing);

    // The invite code field is no word to correct or capitalise
    final inviteField = tester.widget<TextField>(fields.at(2));
    expect(inviteField.enableSuggestions, isFalse);
    expect(inviteField.autocorrect, isFalse);
    expect(inviteField.textCapitalization, TextCapitalization.none);
    expect(inviteField.autofillHints, contains(AutofillHints.oneTimeCode));
    // The eye button says what it does
    expect(find.byTooltip(l10n.gruppechatShowPassword), findsOneWidget);
  });

  testWidgets('several roles are picked in one go and saved together', (
    tester,
  ) async {
    Set<String>? saved;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await showMemberRolesDialog(
                context: context,
                roles: const [
                  (id: 'gamers', name: 'Gamers'),
                  (id: 'kokker', name: 'Kokker'),
                  (id: 'syklister', name: 'Syklister'),
                ],
                assigned: const ['kokker'],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = L10n.of(tester.element(find.byType(AlertDialog)));

    await tester.tap(find.text('@gamers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('@kokker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('@syklister'));
    await tester.pumpAndSettle();
    // Still open after each tap
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();
    expect(saved, {'gamers', 'syklister'});
  });

  testWidgets('a colour swatch is a named, selectable 44 px button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: GroupColorSwatch(
              color: const Color(0xFFF8BBD0),
              selected: true,
              label: 'Farge 3',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(GroupColorSwatch)), const Size(44, 44));
    expect(
      tester.getSemantics(find.byType(GroupColorSwatch)),
      matchesSemantics(
        label: 'Farge 3',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });
}
