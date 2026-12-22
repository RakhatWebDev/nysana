import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_providers.dart';

/// Takes a target photo (T20); null when cancelled, too large or without a
/// camera (an iPhone asks for the camera once, and a refusal is an error
/// here); the last two are said in a snack bar.
Future<Uint8List?> takeTargetPhoto(BuildContext context, WidgetRef ref) async {
  final l10n = NysanaAppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final Uint8List? bytes;
  try {
    bytes = await ref.read(trainingPhotoPickerProvider)();
  } on PlatformException {
    messenger.showSnackBar(SnackBar(content: Text(l10n.trainingPhotoNoCamera)));
    return null;
  }
  if (bytes == null || bytes.isEmpty) return null;
  if (bytes.length > trainingPhotoMaxBytes) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.trainingPhotoTooBig)));
    return null;
  }
  return bytes;
}

/// The photo of an end; a tap opens it full screen.
class EndPhotoThumb extends ConsumerWidget {
  const EndPhotoThumb({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final photo = ref.watch(trainingEndPhotoProvider(path));
    return SizedBox(
      height: 180,
      child: switch (photo) {
        AsyncData(value: final bytes?) => GestureDetector(
          key: const ValueKey('training-end-photo'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => _PhotoViewer(bytes: bytes),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NysanaRadii.md),
            child: Image.memory(bytes, fit: BoxFit.cover),
          ),
        ),
        AsyncLoading() => const Center(child: CircularProgressIndicator()),
        _ => Center(
          child: Text(
            l10n.trainingPhotoNotYet,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      },
    );
  }
}

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trainingPhotoButton)),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.memory(bytes)),
      ),
    );
  }
}
