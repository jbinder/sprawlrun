import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/achievement.dart';
import '../models/stats.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../theme/cyber_theme.dart';
import '../util/format.dart';
import '../widgets/filter_rail.dart';
import '../widgets/panels.dart';
import '../widgets/progress.dart';
import '../l10n/l10n.dart';
import 'share_screen.dart';

/// The wall. Earned first, then whatever is closest to falling.
class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  AchCategory? _filter;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final wall = state.achievementWall;
    final shown = _filter == null ? wall : wall.where((v) => v.def.category == _filter).toList();
    final earned = wall.where((v) => v.earned).length;

    // Horizontal padding sits on each child rather than on the list, so the
    // filter rail can run under the screen edge and show it has more.
    const gutter = EdgeInsets.symmetric(horizontal: 16);
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 28),
      children: [
        Padding(padding: gutter, child: _WallHeader(earned: earned, total: wall.length)),
        const SizedBox(height: 16),
        FilterRail(
          padding: gutter,
          children: [
            RailChip(
              label: L.of(context).filterAll,
              selected: _filter == null,
              onTap: () => setState(() => _filter = null),
            ),
            for (final category in AchCategory.values) ...[
              const SizedBox(width: 8),
              RailChip(
                label: category.label,
                icon: category.icon,
                selected: _filter == category,
                onTap: () => setState(() => _filter = category),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        for (final view in shown) ...[
          Padding(padding: gutter, child: _AchievementCard(view: view, stats: state.achievementStats)),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _WallHeader extends StatelessWidget {
  const _WallHeader({required this.earned, required this.total});

  final int earned;
  final int total;

  @override
  Widget build(BuildContext context) {
    return NeonPanel(
      accent: earned == total ? Cy.amber : Cy.rule,
      lit: earned == total,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$earned', style: CyType.readout(36, Cy.amber)),
              Text(' / $total', style: CyType.mono(size: 16, color: Cy.inkDim)),
              const Spacer(),
              Text(L.of(context).wallUnlocked, style: CyType.label(size: 10)),
            ],
          ),
          const SizedBox(height: 12),
          ThinBar(progress: total == 0 ? 0 : earned / total, color: Cy.amber, height: 4),
        ],
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({required this.view, required this.stats});

  final AchievementView view;
  final LifetimeStats stats;

  @override
  Widget build(BuildContext context) {
    final def = view.def;
    final tier = def.tier.color;
    final accent = view.earned ? tier : Cy.rule;

    return NeonPanel(
      accent: accent,
      cut: 10,
      fill: view.earned ? Cy.panel : Cy.v0id,
      lit: view.earned && def.tier == AchTier.legend,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: view.earned ? tier.withValues(alpha: 0.14) : Colors.transparent,
              border: Border.all(color: view.earned ? tier : Cy.rule),
            ),
            child: Icon(def.category.icon, size: 18, color: view.earned ? tier : Cy.ghost),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        def.title,
                        style: CyType.body(
                          size: 15,
                          weight: FontWeight.w700,
                          color: view.earned ? Cy.ink : Cy.inkDim,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CyberTag(def.tier.label, color: view.earned ? tier : Cy.ghost),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  def.description,
                  style: CyType.body(size: 13, color: view.earned ? Cy.inkDim : Cy.ghost, height: 1.3),
                ),
                const SizedBox(height: 9),
                if (view.earned)
                  Row(
                    children: [
                      Icon(Icons.check, size: 12, color: Cy.green),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          view.earnedAt == null
                              ? L.of(context).wallUnlocked
                              : L.of(context).wallUnlockedOn(Fmt.date(view.earnedAt!)),
                          style: CyType.mono(size: 10, color: Cy.green),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ShareScreen.achievement(def, earnedAt: view.earnedAt),
                          ),
                        ),
                        icon: const Icon(Icons.share_outlined, size: 18),
                        color: Cy.inkDim,
                        visualDensity: VisualDensity.compact,
                        tooltip: L.of(context).shareAsImage,
                      ),
                    ],
                  )
                else ...[
                  ThinBar(progress: view.progress, color: tier.withValues(alpha: 0.8)),
                  const SizedBox(height: 5),
                  Text(def.progressLabel(stats), style: CyType.mono(size: 10, color: Cy.ghost)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
