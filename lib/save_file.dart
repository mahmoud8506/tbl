/// Saving a generated file: a browser download on the web, a real file on disk
/// on Android and desktop.
export 'save_file_io.dart' if (dart.library.html) 'save_file_web.dart';
