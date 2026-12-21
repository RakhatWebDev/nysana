import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/broadcast_repository.dart';
import '../../data/operator_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// Public link configuration only: not a stream-key/encoder console.
class BroadcastCard extends ConsumerWidget {
  const BroadcastCard({super.key, required this.tournamentId});
  final String tournamentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AdminLocalizations.of(context);
    final state = ref.watch(broadcastSettingsProvider(tournamentId));
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.arenaBroadcast, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: NysanaSpacing.sm),
          switch (state) {
            AsyncData(value: OpOk(:final value)) => _BroadcastForm(
              key: ValueKey('$tournamentId/${value ?? ""}'),
              tournamentId: tournamentId,
              url: value,
            ),
            AsyncData(value: OpFailed(:final error)) => ErrorBanner(
              message: l.opError(error),
              onRetry: () =>
                  ref.invalidate(broadcastSettingsProvider(tournamentId)),
            ),
            AsyncError() => ErrorBanner(
              onRetry: () =>
                  ref.invalidate(broadcastSettingsProvider(tournamentId)),
            ),
            _ => const LinearProgressIndicator(),
          },
        ],
      ),
    );
  }
}

class _BroadcastForm extends ConsumerStatefulWidget {
  const _BroadcastForm({super.key, required this.tournamentId, this.url});
  final String tournamentId;
  final String? url;

  @override
  ConsumerState<_BroadcastForm> createState() => _BroadcastFormState();
}

class _BroadcastFormState extends ConsumerState<_BroadcastForm> {
  late final _controller = TextEditingController(text: widget.url);
  bool _confirmed = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save({required bool remove}) async {
    if (_busy) return;
    final l = AdminLocalizations.of(context);
    final id = widget.tournamentId;
    final url = remove ? null : canonicalBroadcastUrl(_controller.text.trim());
    if (!remove && (url == null || !_confirmed)) {
      setState(() => _error = l.arenaInvalidUrl);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(broadcastRepositoryProvider).save(id, url);
      if (!mounted) return;
      switch (result) {
        case OpOk():
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l.arenaSaved)));
          ref.invalidate(broadcastSettingsProvider(id));
        case OpFailed(:final error):
          setState(() => _error = l.opError(error));
      }
    } on Object {
      if (mounted) {
        setState(() => _error = NysanaUiLocalizations.of(context).errorGeneric);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AdminLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.arenaBroadcastHint),
        const SizedBox(height: NysanaSpacing.md),
        Text(widget.url == null ? l.arenaNoLink : l.arenaLinkConfigured),
        const SizedBox(height: NysanaSpacing.sm),
        TextField(
          key: const ValueKey('arena-video-url'),
          controller: _controller,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: l.arenaVideoUrl,
            hintText: 'https://www.youtube.com/watch?v=…',
            errorText: _error,
          ),
          keyboardType: TextInputType.url,
          onChanged: (_) => setState(() {
            _confirmed = false;
            _error = null;
          }),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _confirmed,
          onChanged: _busy
              ? null
              : (v) => setState(() => _confirmed = v ?? false),
          title: Text(l.arenaPermission),
        ),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.sm,
          children: [
            FilledButton.icon(
              key: const ValueKey('arena-save-video'),
              onPressed: _busy || !_confirmed
                  ? null
                  : () => _save(remove: false),
              icon: const Icon(Icons.save_outlined),
              label: Text(l.arenaSaveLink),
            ),
            OutlinedButton.icon(
              key: const ValueKey('arena-remove-video'),
              onPressed: _busy || widget.url == null
                  ? null
                  : () => _save(remove: true),
              icon: const Icon(Icons.link_off),
              label: Text(l.arenaRemoveLink),
            ),
          ],
        ),
      ],
    );
  }
}
