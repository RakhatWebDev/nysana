import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/pilot.dart';

/// Picks a screenshot from the phone's gallery (or a file in a browser).
/// Widget tests override it.
typedef ReportShotPicker = Future<Uint8List?> Function();

final reportShotPickerProvider = Provider<ReportShotPicker>(
  (ref) => _pickShot,
  name: 'reportShotPickerProvider',
);

Future<Uint8List?> _pickShot() async {
  final x = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1280,
    maxHeight: 1280,
    imageQuality: 70,
  );
  return x?.readAsBytes();
}

/// JPEG or PNG by its first bytes: what the server takes.
bool isReportImage(Uint8List bytes) =>
    (bytes.length > 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) ||
    (bytes.length > 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47);

/// «Сообщить о проблеме» (`/me/report`): a few words and, if wanted, a
/// screenshot. The version, the phone model and the screen the person came
/// from go along by themselves. Without the internet the report waits on the
/// phone and leaves later.
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  final _text = TextEditingController();
  Uint8List? _shot;
  String? _shotError;
  var _sending = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final l10n = NysanaAppLocalizations.of(context);
    Uint8List? bytes;
    try {
      bytes = await ref.read(reportShotPickerProvider)();
    } catch (_) {
      bytes = null;
    }
    if (bytes == null || !mounted) return;
    setState(() {
      if (!isReportImage(bytes!)) {
        _shotError = l10n.reportShotNotImage;
      } else if (bytes.length > pilotMaxShotBytes) {
        _shotError = l10n.reportShotTooBig;
      } else {
        _shot = bytes;
        _shotError = null;
      }
    });
  }

  Future<void> _send() async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _sending = true);
    final sent = await ref
        .read(pilotProvider)
        .report(text: _text.text, shot: _shot);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(sent ? l10n.reportSent : l10n.reportQueued)),
    );
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/me');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final pilot = ref.watch(pilotProvider);
    final canSend = pilot.enabled && !_sending && _text.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reportTitle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!pilot.enabled)
                  Padding(
                    padding: const EdgeInsets.only(bottom: NysanaSpacing.lg),
                    child: Text(l10n.reportUnavailable),
                  ),
                Text(l10n.reportHint, style: theme.textTheme.bodyMedium),
                const SizedBox(height: NysanaSpacing.md),
                TextField(
                  controller: _text,
                  minLines: 4,
                  maxLines: 10,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: l10n.reportTextLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: NysanaSpacing.md),
                if (_shot != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NysanaRadii.sm),
                    child: Image.memory(
                      _shot!,
                      height: 240,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                  NysanaButton(
                    label: l10n.reportShotRemove,
                    variant: NysanaButtonVariant.text,
                    onPressed: () => setState(() => _shot = null),
                  ),
                ] else
                  NysanaButton(
                    label: l10n.reportShotAdd,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () => unawaited(_pick()),
                  ),
                if (_shotError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: NysanaSpacing.xs),
                    child: Text(
                      _shotError!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                const SizedBox(height: NysanaSpacing.md),
                Text(
                  l10n.reportAutoAttached,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: NysanaSpacing.lg),
                NysanaButton(
                  label: l10n.reportSend,
                  onPressed: canSend ? () => unawaited(_send()) : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
