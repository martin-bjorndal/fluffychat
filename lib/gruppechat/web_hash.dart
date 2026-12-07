/// The address to switch to when the web app starts with [hash] (the
/// browser's `location.hash`, `#` included), or null to keep it.
///
/// A sign-in through the server's own page (OIDC) comes back with its answer
/// in the fragment (`#state=…&code=…`); behind a `?` the router reads it as
/// query parameters. The app's own pages (`#/rooms/!…`) stay as they are, so
/// reloading a chat opens that chat.
///
/// FluffyChat checked `!hash.startsWith('/')`, which every hash passes since it
/// starts with `#`, so every address became `#?/…`: the router read that as
/// `/` and sent people to the chat list.
String? gruppechatStartHash(String hash) {
  if (hash.length < 2 || hash.startsWith('#/') || hash.startsWith('#?')) {
    return null;
  }
  return hash.replaceFirst('#', '#?');
}
