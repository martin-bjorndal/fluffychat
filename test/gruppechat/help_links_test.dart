// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/gruppechat/help_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app links to no English FluffyChat posts on ko-fi', () {
    for (final link in GruppechatHelpLinks.all) {
      if (link == null) continue;
      expect(Uri.parse(link).host, isNot(contains('ko-fi')));
    }
    // FluffyChat's own help links stay unused
    const fluffyChatLinks = [
      'AppConfig.encryptionTutorial',
      'AppConfig.howDoIGetStickersTutorial',
      'AppConfig.enablePushTutorial',
    ];
    final users = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final link in fluffyChatLinks) {
        if (source.contains(link)) users.add('${file.path}: $link');
      }
    }
    expect(users, isEmpty);
  });
}
