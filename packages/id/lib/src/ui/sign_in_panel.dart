import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_id_localizations.dart';
import '../google/google_auth_adapter.dart';
import '../google/google_rendered_button.dart';
import '../id_error.dart';
import '../id_error_messages.dart';
import '../providers.dart';

/// Sign-in to Nysana ID (platform spec §3.1): Google, then a one-time code by
/// email (owner decision B). Shared by apps/nysana and apps/admin.
///
/// The panel never navigates: a successful sign-in changes
/// `sessionProvider`, and the app decides where to go. Google UI comes from
/// `googleAuthAdapterProvider`: null shows no Google button; a
/// [GoogleRenderedButton] that is available shows Google's own button;
/// otherwise the panel's button calls `IdRepository.signInWithGoogle()`.
///
/// Errors are shown by their translation keys, never raw SDK text: a wrong
/// address or code under its field, anything else in an [ErrorBanner] whose
/// «Повторить» repeats the failed step. Closing Google's sheet shows nothing.
class IdSignInPanel extends ConsumerStatefulWidget {
  const IdSignInPanel({super.key});

  @override
  ConsumerState<IdSignInPanel> createState() => _IdSignInPanelState();
}

enum _Step { email, code }

/// What a banner's «Повторить» repeats.
enum _Action { google, send, verify }

class _IdSignInPanelState extends ConsumerState<IdSignInPanel> {
  final _email = TextEditingController();
  final _code = TextEditingController();

  var _step = _Step.email;

  /// The command running now, if any. One at a time.
  _Action? _busy;

  /// An error shown under the email or code field.
  IdError? _fieldError;

  /// An error shown in the banner, and the step its «Повторить» repeats.
  (IdError, _Action)? _bannerError;

  /// After «Отправить код ещё раз» succeeded.
  var _resent = false;

  /// The email the code was sent to (the field may be edited afterwards).
  String _sentTo = '';

  Future<bool>? _googleButtonAvailable;
  GoogleAuthAdapter? _adapterOfFuture;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(_Action action) async {
    if (_busy != null) return;
    final repo = ref.read(idRepositoryProvider);
    setState(() {
      _busy = action;
      _fieldError = null;
      _bannerError = null;
      _resent = false;
    });
    final resending = action == _Action.send && _step == _Step.code;
    final email = resending ? _sentTo : _email.text.trim();
    final result = switch (action) {
      _Action.google => await repo.signInWithGoogle(),
      _Action.send => await repo.sendEmailCode(email),
      _Action.verify => await repo.verifyEmailCode(_sentTo, _code.text.trim()),
    };
    if (!mounted) return;
    setState(() {
      _busy = null;
      switch (result.error) {
        case null:
          if (action == _Action.send) {
            _sentTo = email;
            _resent = resending;
            _step = _Step.code;
            _code.clear();
          }
        case IdError.cancelled:
          break;
        case IdError.invalidEmail when action == _Action.send:
        case IdError.codeInvalid || IdError.codeExpired
            when action == _Action.verify:
          _fieldError = result.error;
        case final IdError error:
          _bannerError = (error, action);
      }
    });
  }

  void _changeEmail() => setState(() {
    _step = _Step.email;
    _fieldError = null;
    _bannerError = null;
    _resent = false;
    _code.clear();
  });

  Future<bool> _availableOf(GoogleAuthAdapter adapter) {
    // One future per adapter: a rebuild must not ask again.
    if (!identical(adapter, _adapterOfFuture) ||
        _googleButtonAvailable == null) {
      _adapterOfFuture = adapter;
      _googleButtonAvailable = adapter is GoogleRenderedButton
          ? (adapter as GoogleRenderedButton).available
          : Future.value(false);
    }
    return _googleButtonAvailable!;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaIdLocalizations.of(context);
    final adapter = ref.watch(googleAuthAdapterProvider);
    final banner = _bannerError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (banner != null) ...[
          ErrorBanner(
            message: l10n.message(banner.$1),
            onRetry: () => unawaited(_run(banner.$2)),
          ),
          const SizedBox(height: NysanaSpacing.lg),
        ],
        if (adapter != null) ...[
          _google(context, l10n, adapter),
          const SizedBox(height: NysanaSpacing.xl),
          Text(
            l10n.signInOr,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: NysanaSpacing.lg),
        ],
        ...switch (_step) {
          _Step.email => _emailStep(l10n),
          _Step.code => _codeStep(context, l10n),
        },
      ],
    );
  }

  Widget _google(
    BuildContext context,
    NysanaIdLocalizations l10n,
    GoogleAuthAdapter adapter,
  ) {
    final ownButton = NysanaButton(
      label: l10n.signInGoogle,
      icon: Icons.login,
      variant: NysanaButtonVariant.secondary,
      expanded: true,
      loading: _busy == _Action.google,
      onPressed: _busy == null ? () => unawaited(_run(_Action.google)) : null,
    );
    if (adapter is! GoogleRenderedButton) return ownButton;
    final rendered = adapter as GoogleRenderedButton;
    return FutureBuilder<bool>(
      future: _availableOf(adapter),
      builder: (context, snapshot) => switch (snapshot) {
        AsyncSnapshot(hasData: true, data: true) => Center(
          child: rendered.button(
            locale: Localizations.localeOf(context).languageCode,
          ),
        ),
        AsyncSnapshot(connectionState: ConnectionState.done) => ownButton,
        // Google's script is still loading: keep the place, no flicker.
        _ => const SizedBox(height: NysanaSizes.buttonHeight),
      },
    );
  }

  List<Widget> _emailStep(NysanaIdLocalizations l10n) => [
    NysanaTextField(
      label: l10n.signInEmailLabel,
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.send,
      autofillHints: const [AutofillHints.email],
      errorText: _fieldError == null ? null : l10n.message(_fieldError!),
      enabled: _busy == null,
      onSubmitted: (_) => unawaited(_run(_Action.send)),
    ),
    const SizedBox(height: NysanaSpacing.lg),
    NysanaButton(
      label: l10n.signInEmailSend,
      expanded: true,
      loading: _busy == _Action.send,
      onPressed: _busy == null ? () => unawaited(_run(_Action.send)) : null,
    ),
  ];

  List<Widget> _codeStep(BuildContext context, NysanaIdLocalizations l10n) => [
    Text(
      l10n.signInCodeSent(_sentTo),
      style: Theme.of(context).textTheme.bodyMedium,
    ),
    const SizedBox(height: NysanaSpacing.lg),
    _CodeField(
      label: l10n.signInCodeLabel,
      controller: _code,
      errorText: _fieldError == null ? null : l10n.message(_fieldError!),
      enabled: _busy == null,
      onSubmitted: () => unawaited(_run(_Action.verify)),
    ),
    const SizedBox(height: NysanaSpacing.lg),
    NysanaButton(
      label: l10n.signInVerify,
      expanded: true,
      loading: _busy == _Action.verify,
      onPressed: _busy == null ? () => unawaited(_run(_Action.verify)) : null,
    ),
    if (_resent) ...[
      const SizedBox(height: NysanaSpacing.sm),
      Text(
        l10n.signInResent,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
    const SizedBox(height: NysanaSpacing.sm),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: NysanaSpacing.sm,
      children: [
        NysanaButton(
          label: l10n.signInResend,
          variant: NysanaButtonVariant.text,
          loading: _busy == _Action.send,
          onPressed: _busy == null ? () => unawaited(_run(_Action.send)) : null,
        ),
        NysanaButton(
          label: l10n.signInChangeEmail,
          variant: NysanaButtonVariant.text,
          onPressed: _busy == null ? _changeEmail : null,
        ),
      ],
    ),
  ];
}

/// The 6-digit code: digits only, the one-time-code autofill hint.
class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.label,
    required this.controller,
    required this.errorText,
    required this.enabled,
    required this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? errorText;
  final bool enabled;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    autofocus: true,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.done,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    onSubmitted: (_) => onSubmitted(),
    decoration: InputDecoration(labelText: label, errorText: errorText),
  );
}
