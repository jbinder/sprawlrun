import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/l10n.dart';
import '../models/achievement.dart';
import '../models/profile.dart';
import '../models/run_record.dart';
import '../models/share_facts.dart';
import '../models/share_style.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../theme/cyber_theme.dart';
import '../widgets/filter_rail.dart';
import '../widgets/panels.dart';
import '../widgets/setting_rows.dart';
import '../widgets/share_card.dart';
import '../widgets/sub_screen.dart';

/// Hands a finished image to other apps under a file name. Injected so a test can receive it.
typedef ShareImage = Future<void> Function(Uint8List png, String fileName);

/// The image a run or an achievement is about to be shared as, and what goes
/// on it. Nothing leaves the app before the runner has seen it here.
class ShareScreen extends StatefulWidget {
  const ShareScreen.run(RunRecord this.run, {super.key, this.trace = const [], this.share = shareImage})
    : achievement = null,
      earnedAt = null;

  const ShareScreen.achievement(AchievementDef this.achievement, {super.key, this.earnedAt, this.share = shareImage})
    : run = null,
      trace = const [];

  final RunRecord? run;

  /// The run's route. Passed in, since a stored run is listed without it.
  final List<TracePoint> trace;
  final AchievementDef? achievement;
  final DateTime? earnedAt;
  final ShareImage share;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  final GlobalKey _card = GlobalKey();

  /// Off every time and never remembered: a route shows where someone runs, so
  /// each image that carries one is a decision of its own.
  bool _showRoute = false;
  bool _sharing = false;

  Future<void> _share(ShareFacts facts) async {
    setState(() => _sharing = true);
    try {
      final boundary = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: ShareCard.pixelRatio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await widget.share(data!.buffer.asUint8List(), facts.fileName(DateTime.now()));
      } finally {
        image.dispose();
      }
    } on Object catch (e) {
      debugPrint('Sharing the image failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.of(context).shareImageFailed, style: CyType.body(size: 14, color: Cy.red))),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = context.read<AppState>();
    final profile = context.select<AppState, Profile>((s) => s.profile);
    final callsign = profile.chosenCallsign;
    final run = widget.run;
    final facts = run != null
        ? ShareFacts.run(run, profile.units)
        : ShareFacts.achievement(widget.achievement!, earnedAt: widget.earnedAt);
    final hasRoute = widget.trace.length > 1;

    return SubScreen(
      title: l.shareTitle,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: ShareCard.size.width),
            child: AspectRatio(
              aspectRatio: ShareCard.size.aspectRatio,
              child: FittedBox(
                child: RepaintBoundary(
                  key: _card,
                  child: ShareCard(
                    facts: facts,
                    style: profile.shareStyle,
                    callsign: profile.shareCallsign ? callsign : null,
                    route: _showRoute ? widget.trace : null,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        SectionHeader(l.shareStyle),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final style in ShareStyle.values)
              RailChip(
                label: style.label,
                selected: style == profile.shareStyle,
                onTap: () {
                  if (style == state.profile.shareStyle) return;
                  state.updateProfile(state.profile.copyWith(shareStyle: style));
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (callsign != null)
          SwitchRow(
            label: l.shareShowCallsign,
            value: profile.shareCallsign,
            onChanged: (v) => state.updateProfile(state.profile.copyWith(shareCallsign: v)),
          ),
        if (hasRoute)
          SwitchRow(
            label: l.shareShowRoute,
            subtitle: l.shareRouteNote,
            value: _showRoute,
            onChanged: (v) => setState(() => _showRoute = v),
          ),
        const SizedBox(height: 18),
        CyberButton(label: l.shareAction, icon: Icons.share_outlined, onPressed: _sharing ? null : () => _share(facts)),
      ],
    );
  }
}

/// Writes [png] to the cache and opens the share sheet on it. The sheet works
/// from its own copy, so ours is deleted afterwards and images do not pile up.
Future<void> shareImage(Uint8List png, String fileName) async {
  final file = File('${(await getTemporaryDirectory()).path}/$fileName');
  try {
    await file.writeAsBytes(png);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')]));
  } finally {
    if (await file.exists()) await file.delete();
  }
}
