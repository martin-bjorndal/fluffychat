// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/voice_menu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Synnøve: «på plusstegnet i meldingsmenyen, legg til taleopptak»
  test('the plus menu offers a voice message where the app records', () {
    expect(gruppechatVoiceInAddMenu(canRecord: true, editing: false), isTrue);
    // Not while editing a message, nor in the web app, which can't record
    expect(gruppechatVoiceInAddMenu(canRecord: true, editing: true), isFalse);
    expect(gruppechatVoiceInAddMenu(canRecord: false, editing: false), isFalse);
  });
}
