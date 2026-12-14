import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import 'club_providers.dart';
import 'club_text.dart';

final _previewProvider = FutureProvider.autoDispose
    .family<ClubPreview?, String>(
      (ref, code) => ref.watch(clubRepositoryProvider).preview(code),
    );

/// Joining a club by its QR or code (`/club/join/:code`, T32): the club's
/// name and city, the consent line, «Отправить заявку».
class ClubJoinScreen extends ConsumerStatefulWidget {
  const ClubJoinScreen({required this.code, super.key});

  final String code;

  @override
  ConsumerState<ClubJoinScreen> createState() => _ClubJoinScreenState();
}

class _ClubJoinScreenState extends ConsumerState<ClubJoinScreen> {
  bool _sending = false;
  bool _sent = false;

  Future<void> _send() async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      await ref.read(clubRepositoryProvider).join(widget.code);
      ref.invalidate(myClubsProvider);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(clubErrorText(l10n, e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(sessionProvider).value;
    Widget body;
    if (session is! SignedInSession) {
      body = _Message(
        text: l10n.clubSignIn,
        action: l10n.clubSignIn,
        onAction: () => context.push('/sign-in'),
      );
    } else if (session.profile is ProfileNone) {
      body = _Message(
        text: l10n.clubNeedId,
        action: l10n.clubGetId,
        onAction: () => context.go('/me/find'),
      );
    } else {
      body = switch (ref.watch(_previewProvider(widget.code))) {
        AsyncData(value: null) => _Message(text: l10n.clubJoinUnknown),
        AsyncData(value: final club?) => Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(club.name, style: theme.textTheme.headlineSmall),
              Text(club.city, style: theme.textTheme.bodyMedium),
              const SizedBox(height: NysanaSpacing.lg),
              if (_sent)
                Text(
                  l10n.clubPending,
                  key: const ValueKey('club-join-sent'),
                  style: theme.textTheme.titleMedium,
                )
              else ...[
                Text(l10n.clubJoinConsent, style: theme.textTheme.bodySmall),
                const SizedBox(height: NysanaSpacing.md),
                NysanaButton(
                  key: const ValueKey('club-join-send'),
                  label: l10n.clubJoinSend,
                  loading: _sending,
                  onPressed: _send,
                ),
              ],
            ],
          ),
        ),
        AsyncError(:final error) => _Message(
          text: clubErrorText(l10n, error),
          action: l10n.clubRetry,
          onAction: () => ref.invalidate(_previewProvider(widget.code)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      };
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.clubJoinTitle)),
      body: body,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action case final a?) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(label: a, onPressed: onAction),
          ],
        ],
      ),
    ),
  );
}
