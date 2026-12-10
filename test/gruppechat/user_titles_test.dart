// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Wish from 1.1.57 (Tor Helge): a title after your name in the chat. What
// counts as a title; it is looked up against the test server in
// test/e2e/user_titles_test.dart.

import 'package:fluffychat/gruppechat/user_titles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('normalizeUserTitle', () {
    test('trims and keeps a plain title', () {
      expect(normalizeUserTitle('  Subsea Specialist '), 'Subsea Specialist');
    });

    test('puts a title on one line', () {
      expect(
        normalizeUserTitle('Subsea\n\nSpecialist\t!'),
        'Subsea Specialist !',
      );
    });

    test('nothing but spaces is no title', () {
      expect(normalizeUserTitle(''), null);
      expect(normalizeUserTitle(' \n '), null);
    });

    test('cuts a long title, without splitting an emoji', () {
      final long = 'a' * (userTitleMaxLength - 1) + '👨‍👩‍👧' + 'bbb';
      final title = normalizeUserTitle(long)!;
      expect(title, 'a' * (userTitleMaxLength - 1) + '👨‍👩‍👧');
      expect(title.characters.length, userTitleMaxLength);
    });

    test('takes away hidden characters, but not the joiners emoji need', () {
      // A right-to-left override would turn the name around
      expect(normalizeUserTitle('Sjef\u202Eeh'), 'Sjefeh');
      expect(normalizeUserTitle('Sj\u200Bef\u0007'), 'Sjef');
      expect(normalizeUserTitle('\u202E'), null);
      expect(normalizeUserTitle('Sjef \u200B Bas'), 'Sjef Bas');
      // The flag of Scotland is made of tags
      expect(
        normalizeUserTitle(
          'Team \u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}',
        ),
        'Team \u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}',
      );
      expect(normalizeUserTitle('Familie 👨‍👩‍👧'), 'Familie 👨‍👩‍👧');
    });
  });

  group('userTitleFromProfile', () {
    test('reads the title', () {
      expect(
        userTitleFromProfile({userTitleField: ' Subsea Specialist'}),
        'Subsea Specialist',
      );
    });

    test('a field that is no text, or none, is no title', () {
      expect(userTitleFromProfile({userTitleField: 42}), null);
      expect(userTitleFromProfile({userTitleField: ''}), null);
      expect(userTitleFromProfile({}), null);
    });
  });
}
