import 'package:fluffychat/gruppechat/web_hash.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reloading a chat in the browser keeps the chat open', () {
    expect(gruppechatStartHash('#/rooms/!HtwXabc:chat.xn--c-5ga.no'), isNull);
    expect(gruppechatStartHash('#/rooms/settings/devices'), isNull);
    expect(gruppechatStartHash('#/rooms'), isNull);
  });

  test('a sign-in answer in the fragment becomes query parameters', () {
    expect(
      gruppechatStartHash('#state=abc&code=def'),
      '#?state=abc&code=def',
    );
  });

  test('no address, or one already moved, stays as it is', () {
    expect(gruppechatStartHash(''), isNull);
    expect(gruppechatStartHash('#'), isNull);
    expect(gruppechatStartHash('#?state=abc&code=def'), isNull);
  });
}
