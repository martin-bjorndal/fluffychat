// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/account_menu.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Martin: the menu behind your picture showed «Rediger pakker for denne
  // kontoen», for FluffyChat's several accounts, which nobody here has.
  testWidgets('the account menu has no accounts, bundles or «add account»', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: PopupMenuButton<Object>(
            key: const Key('menu'),
            itemBuilder: accountMenuEntries,
          ),
        ),
      ),
    );
    // The texts load first
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu')));
    await tester.pumpAndSettle();

    final l10n = L10n.of(tester.element(find.byType(Scaffold)));
    for (final shown in [
      l10n.createGroup,
      l10n.setStatus,
      l10n.gruppechatInviteFriend,
      l10n.archive,
      l10n.settings,
    ]) {
      expect(find.text(shown), findsOneWidget, reason: shown);
    }
    for (final hidden in [
      l10n.addAccount,
      l10n.editBundlesForAccount,
      l10n.addToBundle,
      l10n.removeFromBundle,
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    // No pencils for the bundles in the menu
    expect(
      find.descendant(
        of: find.byType(PopupMenuItem<Object>),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );
  });
}
