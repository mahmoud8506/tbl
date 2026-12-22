/// On a phone or desktop the link is shown for the reader to copy; opening it
/// needs the platform browser, which the app does not depend on.
Future<bool> openUrl(String url) async => false;
