import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/operator_types.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import '../../shared/person_tile.dart';
import 'resolve_dialogs.dart';

/// One request: who asks, for whose profile, who created and manages it;
/// Approve / Reject while it waits, the decision once resolved.
class RequestCard extends ConsumerStatefulWidget {
  const RequestCard({super.key, required this.request});

  final ProfileRequest request;

  @override
  ConsumerState<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<RequestCard> {
  bool _busy = false;

  Future<void> _resolve(
    Future<OpResult<void>> Function() call,
    String done,
  ) async {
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
    // Also after a failure: someone else may have resolved it.
    invalidateOperatorData(ref);
  }

  Future<void> _approve() async {
    final l10n = AdminLocalizations.of(context);
    final r = widget.request;
    final endManagers = await showApproveDialog(context, r);
    if (endManagers == null) return;
    await _resolve(
      () => ref
          .read(operatorRepositoryProvider)
          .approve(r.id, endManagers: endManagers),
      l10n.approvedToast,
    );
  }

  Future<void> _reject() async {
    final l10n = AdminLocalizations.of(context);
    final r = widget.request;
    final reason = await showRejectDialog(context, r);
    if (reason == null) return;
    await _resolve(
      () => ref.read(operatorRepositoryProvider).reject(r.id, reason: reason),
      l10n.rejectedToast,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final r = widget.request;
    final pending = r.status == RequestStatus.pending;
    final warnings = [
      if (pending && r.person.owned) l10n.requestOwnedWarning,
      if (pending && r.requesterHasProfile) l10n.requestRequesterHasProfile,
    ];
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(label: l10n.kind(r.kind), kind: StatusKind.info),
              StatusChip(
                label: l10n.status(r.status),
                kind: switch (r.status) {
                  RequestStatus.pending => StatusKind.warning,
                  RequestStatus.approved => StatusKind.success,
                  RequestStatus.rejected => StatusKind.error,
                },
              ),
              Text(
                l10n.requestSubmitted(l10n.dateTime(r.createdAt)),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          Text(
            l10n.requestFrom(l10n.email(r.requesterEmail)),
            style: theme.textTheme.titleMedium,
          ),
          if (r.note case final note?) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.requestNote(note)),
          ],
          const SizedBox(height: NysanaSpacing.md),
          PersonTile(
            person: r.person,
            onTap: () => context.go('/people/${r.person.id}'),
          ),
          if (r.otherPerson case final other?)
            PersonTile(
              person: other,
              onTap: () => context.go('/people/${other.id}'),
            ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.requestManagersTitle, style: theme.textTheme.labelLarge),
          const SizedBox(height: NysanaSpacing.xs),
          if (r.managers.isEmpty)
            Text(l10n.requestNoManagers)
          else
            for (final m in r.managers) ManagerLine(manager: m),
          for (final w in warnings) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(w, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (!pending) ...[
            const SizedBox(height: NysanaSpacing.md),
            Text(
              l10n.requestResolved(
                l10n.email(r.resolvedByEmail),
                r.resolvedAt == null ? '' : l10n.dateTime(r.resolvedAt!),
              ),
              style: theme.textTheme.bodySmall,
            ),
            if (r.resolutionNote case final reason?)
              Text(l10n.requestReason(reason)),
          ] else ...[
            const SizedBox(height: NysanaSpacing.lg),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                NysanaButton(
                  label: l10n.requestApprove,
                  icon: Icons.check,
                  loading: _busy,
                  onPressed: _busy ? null : _approve,
                ),
                NysanaButton(
                  label: l10n.requestReject,
                  icon: Icons.close,
                  variant: NysanaButtonVariant.secondary,
                  onPressed: _busy ? null : _reject,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// «coach@… — тренер, с 09.12.2026» (or «до …» once ended).
class ManagerLine extends StatelessWidget {
  const ManagerLine({super.key, required this.manager});

  final ManagerInfo manager;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final m = manager;
    final when = m.endedAt == null
        ? l10n.managerSince(l10n.date(m.createdAt))
        : l10n.managerEnded(l10n.date(m.endedAt!));
    final text = Text(
      '${l10n.email(m.email)} — ${l10n.relation(m.relation)}, $when',
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.xxs),
      child: m.isActive
          ? text
          : DefaultTextStyle.merge(
              style: TextStyle(color: Theme.of(context).disabledColor),
              child: text,
            ),
    );
  }
}
