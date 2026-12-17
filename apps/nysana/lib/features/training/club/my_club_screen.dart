import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/club_calendar.dart' show clubsWithNewsProvider;
import 'club_providers.dart';
import 'club_text.dart';

/// «Мой клуб» (`/training/club`, T32): the person's clubs, «Создать клуб»
/// and «Вступить по коду».
class MyClubScreen extends ConsumerWidget {
  const MyClubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final Widget body;
    if (session is! SignedInSession) {
      body = _Center(
        text: l10n.clubSignIn,
        action: l10n.clubSignIn,
        onAction: () => context.push('/sign-in'),
      );
    } else if (session.profile is ProfileNone) {
      body = _Center(
        text: l10n.clubNeedId,
        action: l10n.clubGetId,
        onAction: () => context.go('/me/find'),
      );
    } else {
      final clubs = ref.watch(myClubsProvider);
      body = switch (clubs) {
        AsyncData(:final value) => _ClubList(clubs: value),
        AsyncError(:final error) => _Center(
          text: clubErrorText(l10n, error),
          action: l10n.clubRetry,
          onAction: () => ref.invalidate(myClubsProvider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      };
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.clubMine)),
      body: body,
    );
  }
}

class _Center extends StatelessWidget {
  const _Center({required this.text, required this.action, this.onAction});

  final String text;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: NysanaSpacing.md),
          NysanaButton(label: action, onPressed: onAction),
        ],
      ),
    ),
  );
}

class _ClubList extends ConsumerWidget {
  const _ClubList({required this.clubs});

  final List<ClubSummary> clubs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final news = ref.watch(clubsWithNewsProvider).value ?? const {};
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        if (clubs.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: NysanaSpacing.lg),
            child: Text(l10n.clubNone, style: theme.textTheme.titleMedium),
          ),
        for (final c in clubs)
          Padding(
            padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
            child: NysanaCard(
              key: ValueKey('club-${c.id}'),
              onTap: c.status == MemberStatus.active
                  ? () => context.go('/training/club/${c.id}')
                  : null,
              child: Row(
                children: [
                  const Icon(Icons.groups_outlined),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name, style: theme.textTheme.titleMedium),
                        Text(
                          c.status == MemberStatus.pending
                              ? l10n.clubPending
                              : c.city,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (news.contains(c.id))
                    NewsDot(key: ValueKey('club-news-${c.id}')),
                  if (c.status == MemberStatus.active)
                    const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        const SizedBox(height: NysanaSpacing.md),
        NysanaButton(
          key: const ValueKey('club-create'),
          label: l10n.clubCreate,
          icon: Icons.add,
          onPressed: () => _create(context, ref),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        NysanaButton(
          key: const ValueKey('club-join'),
          label: l10n.clubJoinByCode,
          variant: NysanaButtonVariant.secondary,
          onPressed: () => _askCode(context),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final l10n = NysanaAppLocalizations.of(context);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final values = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TwoFieldSheet(
        first: l10n.clubName,
        second: l10n.clubCity,
        action: l10n.clubCreateSave,
      ),
    );
    if (values == null) return;
    try {
      final id = await ref
          .read(clubRepositoryProvider)
          .create(values.$1, values.$2);
      ref.invalidate(myClubsProvider);
      router.go('/training/club/$id');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(clubErrorText(l10n, e))));
    }
  }

  Future<void> _askCode(BuildContext context) async {
    final l10n = NysanaAppLocalizations.of(context);
    final router = GoRouter.of(context);
    final code = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _TwoFieldSheet(first: l10n.clubCodeLabel, action: l10n.clubContinue),
    );
    final c = code?.$1.trim().toUpperCase();
    if (c == null || c.isEmpty) return;
    router.push('/club/join/$c');
  }
}

/// A bottom sheet with one or two text fields and a button.
class _TwoFieldSheet extends StatefulWidget {
  const _TwoFieldSheet({
    required this.first,
    required this.action,
    this.second,
  });

  final String first;
  final String? second;
  final String action;

  @override
  State<_TwoFieldSheet> createState() => _TwoFieldSheetState();
}

class _TwoFieldSheetState extends State<_TwoFieldSheet> {
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  bool get _ready =>
      _a.text.trim().isNotEmpty &&
      (widget.second == null || _b.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      NysanaSpacing.lg,
      NysanaSpacing.lg,
      NysanaSpacing.lg,
      NysanaSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NysanaTextField(
          key: const ValueKey('club-field-1'),
          label: widget.first,
          controller: _a,
          onChanged: (_) => setState(() {}),
        ),
        if (widget.second case final second?) ...[
          const SizedBox(height: NysanaSpacing.md),
          NysanaTextField(
            key: const ValueKey('club-field-2'),
            label: second,
            controller: _b,
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: NysanaSpacing.lg),
        NysanaButton(
          key: const ValueKey('club-field-ok'),
          label: widget.action,
          onPressed: _ready
              ? () =>
                    Navigator.of(context).pop((_a.text.trim(), _b.text.trim()))
              : null,
        ),
      ],
    ),
  );
}

/// A small dot: something new in the club since the last visit.
class NewsDot extends StatelessWidget {
  const NewsDot({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: NysanaAppLocalizations.of(context).clubNews,
    child: Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.symmetric(horizontal: NysanaSpacing.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        shape: BoxShape.circle,
      ),
    ),
  );
}
