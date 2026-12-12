// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// lib/gruppechat/web_text_focus.dart. Bug (1.1.60): in Chrome on a PC the
// message field sometimes took no typing. The web app has semantics on, and
// then the browser types into the semantics tree's own text box. A click on
// a message moves the browser's focus off that box, which stops the typing,
// while the field keeps Flutter's focus and its cursor; clicking back in
// then changes nothing in Flutter, so the typing never starts again. The
// browser's part (its focus events) can't run here; these give the app what
// the browser hook passes on.

import 'package:fluffychat/gruppechat/web_text_focus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FocusNode first;
  late FocusNode second;
  late List<bool> firstChanges;

  Future<void> pumpFields(WidgetTester tester) async {
    first = FocusNode();
    second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextField(key: const Key('first'), focusNode: first),
              TextField(key: const Key('second'), focusNode: second),
            ],
          ),
        ),
      ),
    );
    first.requestFocus();
    await tester.pump();
    firstChanges = [];
    first.addListener(() => firstChanges.add(first.hasFocus));
  }

  int nodeOf(WidgetTester tester, String key) => tester
      .getSemantics(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(EditableText),
        ),
      )
      .id;

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('clicking back into a field the browser took focus from '
      'starts the typing again', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final node = nodeOf(tester, 'first');

    // A click on a message: the browser's focus leaves the field's box
    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: node,
      pageHasFocus: true,
    );
    await frames(tester);
    await lost;
    // The click back into the field
    final done = gruppechatTextFieldGotDomFocus(node);
    await frames(tester);
    await done;

    // Off for a frame and back, so the browser gets the field anew
    expect(firstChanges, [false, true]);
    expect(first.hasFocus, isTrue);
    semantics.dispose();
  });

  testWidgets('a field that kept the browser\'s focus is left alone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final done = gruppechatTextFieldGotDomFocus(nodeOf(tester, 'first'));
    await frames(tester);
    await done;
    expect(firstChanges, isEmpty);
    semantics.dispose();
  });

  testWidgets('switching to another window is left to Flutter', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final node = nodeOf(tester, 'first');
    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: node,
      pageHasFocus: false,
    );
    await frames(tester);
    await lost;
    final done = gruppechatTextFieldGotDomFocus(node);
    await frames(tester);
    await done;
    expect(firstChanges, isEmpty);
    semantics.dispose();
  });

  testWidgets('clicking into another field gives that one the focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    // The browser's focus action for the other field, as the engine sends
    // it, and the engine letting go of the first field's box after
    second.requestFocus();
    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: nodeOf(tester, 'first'),
      pageHasFocus: true,
    );
    await frames(tester);
    await lost;
    final done = gruppechatTextFieldGotDomFocus(nodeOf(tester, 'second'));
    await frames(tester);
    await done;
    expect(second.hasFocus, isTrue);
    expect(firstChanges, [false]);
    semantics.dispose();
  });

  testWidgets('typing on after the click starts the typing again, with the '
      'text and the cursor where they were', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final field = tester.widget<TextField>(find.byKey(const Key('first')));
    await tester.enterText(find.byKey(const Key('first')), 'Hei på deg');
    tester
        .state<EditableTextState>(find.byType(EditableText).first)
        .widget
        .controller
        .selection = const TextSelection.collapsed(
      offset: 3,
    );
    await tester.pump();
    firstChanges.clear();
    final node = nodeOf(tester, 'first');

    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: node,
      pageHasFocus: true,
    );
    await frames(tester);
    await lost;
    final done = gruppechatTypedOutsideTextField();
    await frames(tester);
    await done;

    expect(firstChanges, [false, true]);
    final controller = tester
        .state<EditableTextState>(find.byType(EditableText).first)
        .widget
        .controller;
    expect(controller.text, 'Hei på deg');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
    expect(field.focusNode, first);
    semantics.dispose();
  });

  testWidgets('when Flutter moves the focus itself, the field is left alone '
      'afterwards', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final node = nodeOf(tester, 'first');
    // As a click on a button that takes the focus: Flutter moves it, and
    // the engine lets go of the field's box after
    first.unfocus();
    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: node,
      pageHasFocus: true,
    );
    await frames(tester);
    await lost;
    first.requestFocus();
    await frames(tester);
    firstChanges.clear();
    final done = gruppechatTextFieldGotDomFocus(node);
    await frames(tester);
    await done;
    expect(firstChanges, isEmpty);
    semantics.dispose();
  });

  testWidgets('a field that gets the focus back at once is left '
      'alone', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpFields(tester);
    final node = nodeOf(tester, 'first');
    final lost = gruppechatTextFieldLostDomFocus(
      nodeId: node,
      pageHasFocus: true,
    );
    // Back within the frame
    await gruppechatTextFieldGotDomFocus(node);
    await frames(tester);
    await lost;
    final done = gruppechatTypedOutsideTextField();
    await frames(tester);
    await done;
    expect(firstChanges, isEmpty);
    semantics.dispose();
  });
}
