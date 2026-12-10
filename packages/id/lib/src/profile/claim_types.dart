import 'package:flutter/foundation.dart';

/// Who takes a profile with a claim code from the accreditation sheet.
enum ClaimAs {
  /// The archer: the profile becomes the account's own.
  self('self'),

  /// A child's parent: the account manages the child's profile.
  parent('parent'),

  /// A child's coach: the account manages the child's profile.
  coach('coach');

  const ClaimAs(this.wire);

  final String wire;
}

/// What a claim code leads to, before it is used.
enum ClaimCodeStatus {
  /// Free: it can be taken now.
  available,

  /// Already used by this account.
  mine,

  /// Used by another account.
  used,

  /// The profile already belongs to an account (taken another way).
  owned,
}

/// The profile behind a claim code (`claim_code_preview`).
@immutable
final class ClaimPreview {
  const ClaimPreview({
    required this.personId,
    required this.nysanaNoText,
    required this.displayName,
    required this.isMinor,
    required this.status,
  });

  final String personId;
  final String nysanaNoText;
  final String displayName;
  final bool isMinor;
  final ClaimCodeStatus status;

  @override
  bool operator ==(Object other) =>
      other is ClaimPreview &&
      other.personId == personId &&
      other.nysanaNoText == nysanaNoText &&
      other.displayName == displayName &&
      other.isMinor == isMinor &&
      other.status == status;

  @override
  int get hashCode =>
      Object.hash(personId, nysanaNoText, displayName, isMinor, status);
}

/// A claim code's input as a person types it: letters and digits only,
/// upper case. `abcde-fghjk` → `ABCDEFGHJK`.
String normalizeClaimCode(String code) =>
    code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
