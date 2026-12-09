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

/// «Люди»: search by name or Nysana ID. The query lives in the address
/// (`/people?q=…`), so going back from a card returns to the same results.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key, required this.query});

  final String query;

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  late final _controller = TextEditingController(text: widget.query);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.query.isEmpty) _focus.requestFocus();
  }

  @override
  void didUpdateWidget(PeopleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && _controller.text != widget.query) {
      _controller.text = widget.query;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search() {
    final q = _controller.text.trim();
    context.go(
      q.isEmpty
          ? '/people'
          : Uri(path: '/people', queryParameters: {'q': q}).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final query = widget.query.trim();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: NysanaTextField(
                    label: l10n.peopleSearchLabel,
                    hint: l10n.peopleSearchHint,
                    controller: _controller,
                    focusNode: _focus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: NysanaSpacing.sm),
                IconButton.filled(
                  tooltip: l10n.peopleSearchLabel,
                  icon: const Icon(Icons.search),
                  onPressed: _search,
                ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.lg),
            PeopleResults(
              query: query,
              onOpen: (p) => context.go(
                Uri(
                  path: '/people/${p.id}',
                  queryParameters: query.isEmpty ? null : {'q': query},
                ).toString(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The results of [query] (nothing under two characters).
class PeopleResults extends ConsumerWidget {
  const PeopleResults({
    super.key,
    required this.query,
    required this.onOpen,
    this.exclude = const {},
    this.selectable,
  });

  final String query;
  final ValueChanged<PersonBrief> onOpen;

  /// Ids not to list (the record being merged).
  final Set<String> exclude;

  /// Which results can be tapped; all when null.
  final bool Function(PersonBrief person)? selectable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    if (query.length < 2) {
      return EmptyState(icon: Icons.search, title: l10n.peopleStart);
    }
    return switch (ref.watch(peopleSearchProvider(query))) {
      AsyncData(value: OpOk(:final value)) => () {
        final shown = [
          for (final p in value)
            if (!exclude.contains(p.id)) p,
        ];
        if (shown.isEmpty) {
          return EmptyState(
            icon: Icons.person_search,
            title: l10n.peopleNotFound,
          );
        }
        return Column(
          children: [
            for (final p in shown)
              PersonTile(
                person: p,
                onTap: (selectable?.call(p) ?? true) ? () => onOpen(p) : null,
              ),
          ],
        );
      }(),
      AsyncData(value: OpFailed(:final error)) => ErrorBanner(
        message: l10n.opError(error),
        onRetry: () => ref.invalidate(peopleSearchProvider(query)),
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(peopleSearchProvider(query)),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(NysanaSpacing.xl),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}
