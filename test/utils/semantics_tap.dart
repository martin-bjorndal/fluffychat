// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// The semantics nodes whose label or hint contains [words].
SemanticsFinder _saying(Pattern words) => find.semantics.byPredicate(
  (node) => node.label.contains(words) || node.hint.contains(words),
  describeMatch: (_) => 'a node saying $words',
);

/// The one semantics node whose label or hint contains [words].
SemanticsNode semanticsNodeSaying(Pattern words) =>
    _saying(words).evaluate().single;

/// Taps the semantics node whose label or hint contains [words], as a screen
/// reader does, and as a click does in the web app, which has semantics on
/// from the start. Fails if that node has no tap of its own: a click there
/// then goes to the nearest node above it that has one.
Future<void> tapBySemantics(WidgetTester tester, Pattern words) async {
  final node = semanticsNodeSaying(words);
  expect(
    node.getSemanticsData().hasAction(SemanticsAction.tap),
    isTrue,
    reason: '«${node.label}${node.hint}» takes no tap',
  );
  tester.semantics.tap(_saying(words));
  await tester.pumpAndSettle();
}
