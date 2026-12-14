import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/operator_types.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/person_tile.dart';
import '../../shared/texts.dart';
import 'anonymize_dialog.dart';
import 'merge_dialog.dart';
import 'name_hide_dialog.dart';

/// The operator's card of one person: every field, names, account,
/// managers, merges both ways, requests, name in results; Merge…, Undo the
/// merge, Hide / Show the name, Anonymize.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.personId});

  final String personId;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  bool _busy = false;

  Future<void> _act(Future<OpResult<void>> Function() call, String done) async {
    setState(() => _busy = true);
    final result = await call();
    if (!mounted) return;
    setState(() => _busy = false);
    final l10n = AdminLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          OpOk() => done,
          OpFailed(:final error) => l10n.opError(error),
        }),
      ),
    );
    invalidateOperatorData(ref);
  }

  Future<void> _merge(PersonCard card) async {
    final l10n = AdminLocalizations.of(context);
    final target = await showMergePicker(context, card.brief);
    if (target == null || !mounted) return;
    final from = '${card.brief.nysanaNo} ${card.brief.displayName}';
    final into = '${target.nysanaNo} ${target.displayName}';
    final ok = await showConfirmSheet(
      context,
      title: l10n.mergeConfirmTitle(from, into),
      message: l10n.mergeConfirmMessage(card.brief.nysanaNo, target.nysanaNo),
      confirmLabel: l10n.mergeConfirm,
    );
    if (!ok) return;
    await _act(
      () => ref
          .read(operatorRepositoryProvider)
          .merge(fromId: card.brief.id, intoId: target.id),
      l10n.mergedToast,
    );
  }

  Future<void> _unmerge(PersonCard card) async {
    final l10n = AdminLocalizations.of(context);
    final ok = await showConfirmSheet(
      context,
      title: l10n.unmergeConfirmTitle(card.brief.nysanaNo),
      message: l10n.unmergeConfirmMessage,
      confirmLabel: l10n.personUnmerge,
    );
    if (!ok) return;
    await _act(
      () => ref.read(operatorRepositoryProvider).unmerge(card.brief.id),
      l10n.unmergedToast,
    );
  }

  Future<void> _hideName(PersonCard card) async {
    final l10n = AdminLocalizations.of(context);
    final note = await showHideNameDialog(context, card.brief);
    if (note == null || !mounted) return;
    await _act(
      () => ref
          .read(operatorRepositoryProvider)
          .setNameHidden(card.brief.id, hidden: true, note: note),
      l10n.hiddenToast,
    );
  }

  Future<void> _showName(PersonCard card) async {
    final l10n = AdminLocalizations.of(context);
    final ok = await showConfirmSheet(
      context,
      title: l10n.showNameTitle(
        '${card.brief.nysanaNo} ${card.brief.displayName}',
      ),
      message: l10n.showNameMessage,
      confirmLabel: l10n.personShowName,
    );
    if (!ok) return;
    await _act(
      () => ref
          .read(operatorRepositoryProvider)
          .setNameHidden(card.brief.id, hidden: false),
      l10n.shownToast,
    );
  }

  Future<void> _anonymize(PersonCard card) async {
    final l10n = AdminLocalizations.of(context);
    final input = await showAnonymizeDialog(context, card.brief);
    if (input == null || !mounted) return;
    await _act(
      () => ref
          .read(operatorRepositoryProvider)
          .anonymize(
            card.brief.id,
            reason: input.reason,
            confirmNo: input.confirmNo,
          ),
      l10n.anonymizedToast,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final id = widget.personId;
    final Widget body = switch (ref.watch(personCardProvider(id))) {
      AsyncData(value: OpOk(:final value)) => _card(context, value),
      AsyncData(value: OpFailed(:final error)) => ErrorBanner(
        message: l10n.opError(error),
        onRetry: () => ref.invalidate(personCardProvider(id)),
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(personCardProvider(id)),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: BackButton(
                onPressed: () {
                  final q = GoRouterState.of(context).uri.queryParameters['q'];
                  context.go(
                    q == null
                        ? '/people'
                        : Uri(
                            path: '/people',
                            queryParameters: {'q': q},
                          ).toString(),
                  );
                },
              ),
            ),
            body,
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, PersonCard card) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final p = card.brief;
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: NysanaSpacing.xs),
          ...children,
        ],
      ),
    );
    Widget field(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.xs),
      child: Text('$label: $value'),
    );
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PersonTile(person: p),
          if (card.anonymization case final a?)
            section(l10n.chipAnonymized, [
              Text(
                l10n.personAnonymizedSince(
                  l10n.date(a.at),
                  l10n.email(a.email),
                ),
              ),
              Text(l10n.personAnonymizedReason(a.reason)),
            ]),
          section(l10n.personNames, [
            field(
              l10n.personBaseName,
              [card.familyName, card.givenName, ?card.patronymic].join(' '),
            ),
            for (final e in card.names.entries) field(e.key, e.value),
            if (p.latinName case final latin?) field(l10n.personLatin, latin),
          ]),
          section(l10n.personTitle, [
            if (card.birthDate case final d?)
              field(l10n.personBirthDate, l10n.date(d)),
            if (card.sex case final sex?)
              field(l10n.personSex, sex == 'f' ? l10n.sexFemale : l10n.sexMale),
            if (p.country case final c?) field(l10n.personCountry, c),
            field(
              l10n.personOwner,
              card.ownerId == null
                  ? l10n.personNoOwner
                  : l10n.email(card.ownerEmail),
            ),
            field(l10n.personCreated, l10n.date(card.createdAt)),
          ]),
          section(l10n.personManagers, [
            if (card.managers.isEmpty)
              Text(l10n.requestNoManagers)
            else
              for (final m in card.managers)
                Text(
                  '${l10n.email(m.email)} — ${l10n.relation(m.relation)}, '
                  '${m.endedAt == null ? l10n.managerSince(l10n.date(m.createdAt)) : l10n.managerEnded(l10n.date(m.endedAt!))}',
                ),
          ]),
          section(l10n.personNameSection, [
            if (card.nameHide case final hide?) ...[
              Text(
                l10n.personNameHiddenSince(
                  l10n.date(hide.hiddenAt),
                  l10n.email(hide.email),
                ),
              ),
              if (hide.note case final note?)
                Text(l10n.personNameHiddenNote(note)),
            ] else
              Text(l10n.personNameShown),
          ]),
          if (card.mergedIntoPerson case final into?)
            section(l10n.personMergedInto, [
              PersonTile(
                person: into,
                onTap: () => context.go('/people/${into.id}'),
              ),
            ]),
          if (card.mergedFrom.isNotEmpty)
            section(l10n.personMergedFrom, [
              for (final c in card.mergedFrom)
                PersonTile(
                  person: c,
                  onTap: () => context.go('/people/${c.id}'),
                ),
            ]),
          if (card.requests.isNotEmpty)
            section(l10n.personRequests, [
              for (final r in card.requests)
                Padding(
                  padding: const EdgeInsets.only(bottom: NysanaSpacing.xs),
                  child: Text(
                    '${l10n.kind(r.kind)} · ${l10n.status(r.status)} · '
                    '${l10n.email(r.requesterEmail)} · '
                    '${l10n.dateTime(r.createdAt)}',
                  ),
                ),
            ]),
          const SizedBox(height: NysanaSpacing.xl),
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              if (p.isMerged)
                NysanaButton(
                  label: l10n.personUnmerge,
                  icon: Icons.call_split,
                  variant: NysanaButtonVariant.secondary,
                  loading: _busy,
                  onPressed: _busy ? null : () => _unmerge(card),
                )
              else if (!p.anonymized)
                NysanaButton(
                  label: l10n.personMerge,
                  icon: Icons.merge,
                  variant: NysanaButtonVariant.secondary,
                  loading: _busy,
                  onPressed: _busy ? null : () => _merge(card),
                ),
              // Only at the root of a merge tree: a duplicate shows the
              // tree's hide, and its survivor's card has the button.
              if (!p.isMerged && !p.anonymized)
                card.nameHide == null
                    ? NysanaButton(
                        label: l10n.personHideName,
                        icon: Icons.visibility_off_outlined,
                        variant: NysanaButtonVariant.secondary,
                        loading: _busy,
                        onPressed: _busy ? null : () => _hideName(card),
                      )
                    : NysanaButton(
                        label: l10n.personShowName,
                        icon: Icons.visibility_outlined,
                        variant: NysanaButtonVariant.secondary,
                        loading: _busy,
                        onPressed: _busy ? null : () => _showName(card),
                      ),
              if (!p.isMerged && !p.anonymized)
                NysanaButton(
                  label: l10n.personAnonymize,
                  icon: Icons.person_off_outlined,
                  variant: NysanaButtonVariant.text,
                  loading: _busy,
                  onPressed: _busy ? null : () => _anonymize(card),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
