import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/config.dart';
import 'person_details.dart';

/// T19: a ward who is now an adult takes the profile. A manager taps «Show
/// the code»; the server issues a one-time code (any earlier unused one
/// stops working) and the card shows it with its QR code. The grown-up
/// signs in on their own phone and scans it; then the profile is theirs
/// and the managers' access ends.
class WardHandoverCard extends ConsumerStatefulWidget {
  const WardHandoverCard({
    super.key,
    required this.personId,
    required this.name,
  });

  final String personId;
  final String name;

  @override
  ConsumerState<WardHandoverCard> createState() => _WardHandoverCardState();
}

class _WardHandoverCardState extends ConsumerState<WardHandoverCard> {
  bool _busy = false;
  String? _code;

  Future<void> _issue() async {
    setState(() => _busy = true);
    final result = await ref
        .read(profileRepositoryProvider)
        .issueHandoverCode(widget.personId);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result case RegistryOk(:final value)) _code = value;
    });
    if (result case RegistryFailed(:final error)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NysanaIdLocalizations.of(context).registryMessage(error),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final code = _code;
    final uri = code == null
        ? null
        : ref
              .watch(appConfigProvider)
              .claimUri(code, webOrigin: kIsWeb ? Uri.base.origin : null);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(l10n.wardTransferTitle),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            l10n.wardHandoverHelp(widget.name),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: NysanaSpacing.md),
          if (code == null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: NysanaButton(
                label: l10n.wardHandoverShowCode,
                icon: Icons.qr_code_2,
                loading: _busy,
                onPressed: _busy ? null : () => unawaited(_issue()),
              ),
            )
          else ...[
            if (uri != null)
              Center(
                child: Container(
                  key: const Key('handoverQr'),
                  padding: const EdgeInsets.all(NysanaSpacing.sm),
                  decoration: BoxDecoration(
                    color: NysanaColorSchemes.light.onPrimary,
                    borderRadius: BorderRadius.circular(NysanaRadii.md),
                  ),
                  child: QrImageView(
                    data: uri.toString(),
                    size: 200,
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
            const SizedBox(height: NysanaSpacing.sm),
            SelectableText(
              code,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Text(
              l10n.wardHandoverCodeHelp,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
