import 'dart:async';

/// The newest data when it comes quickly, else what is saved on this device
/// (V3.1.2), so a slow connection never keeps a screen empty. [fresh] goes on
/// and saves its answer for the next time, and [onLate] gets it for the screen
/// that already shows the saved data. Without saved data it is awaited.
Future<List<T>> freshOrSaved<T>(
  Future<List<T>> fresh,
  Future<List<T>> Function() saved, {
  Duration wait = const Duration(seconds: 2),
  void Function(List<T> fresh)? onLate,
}) async {
  // An error that comes after the saved data was used is not news.
  var arrived = false;
  fresh.then((_) => arrived = true).ignore();
  try {
    return await fresh.timeout(wait);
  } on TimeoutException {
    final old = await saved();
    if (old.isEmpty || arrived) return fresh;
    if (onLate != null) fresh.then(onLate).ignore();
    return old;
  }
}
