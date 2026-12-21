import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/config.dart';

/// The address of a public page as this build knows it, or null (an
/// Android build without `NYSANA_PUBLIC_URL`).
final publicProfileUriProvider = Provider.family<Uri?, String>(
  (ref, numberText) => ref
      .watch(appConfigProvider)
      .publicProfileUri(numberText, webOrigin: kIsWeb ? Uri.base.origin : null),
  name: 'publicProfileUriProvider',
);

/// A profile's head: the name, the Nysana ID number, the QR code of its
/// public page with «Copy link» and «Open», and the public page switch.
///
/// The QR code is drawn in graphite on white in both themes, so any
/// camera reads it. Without a known web address (see
/// [publicProfileUriProvider]) the QR code and «Copy link» are left out.
class ProfileCard extends ConsumerWidget {
  const ProfileCard({
    super.key,
    required this.name,
    required this.numberText,
    required this.isPublic,
    required this.isMinor,
    required this.onPublicChanged,
    this.busy = false,
    this.showOpen = true,
  });

  final String name;

  /// `KZ-10001`.
  final String numberText;
  final bool isPublic;
  final bool isMinor;

  /// Null hides the switch.
  final ValueChanged<bool>? onPublicChanged;

  /// A switch change is being saved: the switch is disabled.
  final bool busy;

  /// «Open the public page» (off on the public page itself).
  final bool showOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final uri = ref.watch(publicProfileUriProvider(numberText));
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NysanaHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: NysanaBrandMark()),
                const SizedBox(height: NysanaSpacing.md),
                if (name.isNotEmpty)
                  Text(
                    name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: NysanaBrand.heroInk,
                    ),
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: NysanaSpacing.sm),
                Text(
                  l10n.profileNumberLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: NysanaBrand.heroMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
                SelectableText(
                  numberText,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: NysanaBrand.heroInk,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          if (uri != null && isPublic) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Center(
              child: Semantics(
                label: l10n.profileQrHint,
                image: true,
                child: Container(
                  key: const Key('profileQr'),
                  padding: const EdgeInsets.all(NysanaSpacing.sm),
                  decoration: BoxDecoration(
                    color: NysanaColorSchemes.light.onPrimary,
                    borderRadius: BorderRadius.circular(NysanaRadii.md),
                  ),
                  child: QrImageView(
                    data: uri.toString(),
                    size: 180,
                    padding: EdgeInsets.zero,
                    backgroundColor: NysanaColorSchemes.light.onPrimary,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: NysanaBrand.graphite,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: NysanaBrand.graphite,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              l10n.profileQrHint,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: NysanaSpacing.sm,
              children: [
                NysanaButton(
                  label: l10n.profileCopyLink,
                  icon: Icons.link,
                  variant: NysanaButtonVariant.secondary,
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(
                      ClipboardData(text: uri.toString()),
                    );
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.profileLinkCopied)),
                    );
                  },
                ),
                if (showOpen)
                  NysanaButton(
                    label: l10n.profileOpenPublic,
                    icon: Icons.open_in_new,
                    variant: NysanaButtonVariant.text,
                    onPressed: () => unawaited(context.push('/p/$numberText')),
                  ),
              ],
            ),
          ],
          if (onPublicChanged != null) ...[
            const SizedBox(height: NysanaSpacing.md),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.profilePublicSwitch),
              subtitle: Text(
                [
                  isPublic ? l10n.profilePublicOn : l10n.profilePublicOff,
                  if (isMinor) l10n.profilePublicChild,
                ].join(' '),
              ),
              value: isPublic,
              onChanged: busy ? null : onPublicChanged,
            ),
          ],
        ],
      ),
    );
  }
}
