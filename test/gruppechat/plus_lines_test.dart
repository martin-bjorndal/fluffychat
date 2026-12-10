// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart';

void main() {
  String keep(String text) => gruppechatKeepPlusAsText(text);

  group('A «+» that would start a list', () {
    test('is escaped at the start of a line', () {
      expect(keep('+ ta med kake'), r'\+ ta med kake');
      expect(keep('+ kake\n+ brus'), '\\+ kake\n\\+ brus');
      expect(keep('Husk:\n+ brus'), 'Husk:\n\\+ brus');
      expect(keep('+\tkake'), '\\+\tkake');
    });

    test('is escaped alone on a line, and after up to three spaces', () {
      expect(keep('+'), r'\+');
      expect(keep('+  '), r'\+  ');
      expect(keep('   + kake'), r'   \+ kake');
    });

    test('is escaped in a quote', () {
      expect(keep('> + kake'), r'> \+ kake');
      expect(keep('>> + kake'), r'>> \+ kake');
    });

    test('shows as a plain «+» after markdown', () {
      for (final text in ['+ kake\n+ brus', '+', '> + kake', '**a**\n+ b']) {
        final html = markdown(keep(text));
        expect(html, isNot(contains('<li>')), reason: text);
        expect(html, isNot(contains(r'\+')), reason: text);
        expect(html, contains('+'), reason: text);
      }
    });
  });

  group('Other text is kept as it is', () {
    test('a «+» that is not a list marker', () {
      for (final text in ['+1', '1 + 2', 'a +b', 'kake+', '++ a', '+47 123']) {
        expect(keep(text), text);
      }
    });

    test('«-», «*» and numbered lists still make lists', () {
      for (final text in ['- kake\n- brus', '* kake', '1. kake']) {
        expect(keep(text), text);
        expect(markdown(text), contains('<li>'));
      }
    });

    test('indented code, four spaces or a tab in', () {
      expect(keep('    + kake'), '    + kake');
      expect(keep('\t+ kake'), '\t+ kake');
    });

    test('fenced code and maths blocks', () {
      expect(keep('```\n+ a\n```\n+ b'), '```\n+ a\n```\n\\+ b');
      expect(keep('~~~\n+ a\n~~~\n+ b'), '~~~\n+ a\n~~~\n\\+ b');
      expect(keep('```\n+ a\n+ b'), '```\n+ a\n+ b', reason: 'unclosed');
      expect(
        keep(
          r'$$'
          '\n+ a\n'
          r'$$'
          '\n+ b',
        ),
        '\$\$\n+ a\n\$\$\n\\+ b',
      );
    });

    test('only up to where the fence or maths block ends', () {
      expect(keep('```\n```js\n+ a\n```\n+ b'), '```\n```js\n+ a\n```\n\\+ b');
      expect(keep('\$\$E=mc^2\$\$\n+ b'), '\$\$E=mc^2\$\$\n\\+ b');
      expect(keep('\$\$\nx+y \$\$\n+ b'), '\$\$\nx+y \$\$\n\\+ b');
    });

    test('inline code with three backticks is not a fence', () {
      expect(
        keep('```npm i``` funka ikkje\n+ prøv igjen'),
        '```npm i``` funka ikkje\n\\+ prøv igjen',
      );
    });

    test('without LaTeX, \$\$ is plain text', () {
      expect(
        gruppechatKeepPlusAsText('\$\$ pris\n+ brus', latex: false),
        '\$\$ pris\n\\+ brus',
      );
      expect(
        markdown('\$\$ pris\n\\+ brus', enableLatex: false),
        isNot(contains('<li>')),
      );
    });
  });
}
