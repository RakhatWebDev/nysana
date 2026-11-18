import 'package:flutter/widgets.dart';

/// A Google adapter whose sign-in starts from Google's own button
/// (`WebGoogleAuthAdapter`: Google Identity Services opens its popup only
/// from that button). Its sign-ins arrive by themselves, without a call.
///
/// When [available] is true, show [button]; otherwise show the app's own
/// button calling `IdRepository.signInWithGoogle()`. An adapter that is not
/// a `GoogleRenderedButton` (`AndroidGoogleAuthAdapter`) always uses the
/// app's own button.
abstract interface class GoogleRenderedButton {
  /// Whether [button] can be shown now.
  Future<bool> get available;

  /// Google's sign-in button. [locale] is kk, ru or en.
  Widget button({String? locale});
}
