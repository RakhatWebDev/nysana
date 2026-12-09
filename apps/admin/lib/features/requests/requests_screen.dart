import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/operator_types.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import 'request_card.dart';

/// «Заявки»: requests by status (waiting · approved · rejected). Waiting
/// requests are oldest first and carry Approve / Reject.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key, required this.status});

  final RequestStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final body = switch (ref.watch(requestsProvider(status))) {
      AsyncData(value: OpOk(:final value)) when value.isEmpty => EmptyState(
        icon: Icons.inbox_outlined,
        title: status == RequestStatus.pending
            ? l10n.requestsEmptyPending
            : l10n.requestsEmpty,
      ),
      AsyncData(value: OpOk(:final value)) => ListView.separated(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        itemCount: value.length,
        separatorBuilder: (_, _) => const SizedBox(height: NysanaSpacing.md),
        itemBuilder: (_, i) => RequestCard(request: value[i]),
      ),
      AsyncData(value: OpFailed(:final error)) => Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          message: l10n.opError(error),
          onRetry: () => ref.invalidate(requestsProvider(status)),
        ),
      ),
      AsyncError() => Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          onRetry: () => ref.invalidate(requestsProvider(status)),
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            NysanaSpacing.lg,
            NysanaSpacing.lg,
            NysanaSpacing.lg,
            0,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SegmentedButton<RequestStatus>(
              segments: [
                for (final s in RequestStatus.values)
                  ButtonSegment(value: s, label: Text(l10n.status(s))),
              ],
              selected: {status},
              showSelectedIcon: false,
              onSelectionChanged: (s) => context.go(
                s.first == RequestStatus.pending
                    ? '/requests'
                    : '/requests?status=${s.first.wire}',
              ),
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: NysanaSizes.contentMaxWidth,
              ),
              child: body,
            ),
          ),
        ),
      ],
    );
  }
}
