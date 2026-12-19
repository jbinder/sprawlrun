import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../services/project_links.dart';
import '../services/speech_check.dart';
import '../services/speech_engines/speech_engines.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../theme/cyber_theme.dart';
import '../widgets/panels.dart';
import '../widgets/setting_rows.dart';
import '../widgets/sub_screen.dart';

/// What is wrong with speech, in a sentence, or null when nothing is.
String? speechProblemText(L l, SpeechStatus status) => switch (status.problem) {
  null => null,
  SpeechProblem.noEngine => l.speechNoEngine,
  SpeechProblem.noVoice => l.speechNoVoice,
  SpeechProblem.englishOnly => l.speechEnglishOnly,
  SpeechProblem.pitchIgnored => l.speechPitchIgnored(status.engine.name),
};

/// How speech stands, in a line: what is wrong, or the engine and its voices.
String speechSummary(L l, SpeechStatus status) =>
    speechProblemText(l, status) ?? l.speechReady(status.engine.name, status.voices);

/// Settings → Audio → Speech engine: how speech stands for the app's language,
/// what to do about it in the engine in use, and the engines the app suggests,
/// best first. Checks again on opening and whenever the runner comes back from
/// another app, where they will have done what it said.
class SpeechEngineScreen extends StatefulWidget {
  const SpeechEngineScreen({super.key, this.openSettings = openSpeechSettings});

  final Future<bool> Function() openSettings;

  @override
  State<SpeechEngineScreen> createState() => _SpeechEngineScreenState();
}

class _SpeechEngineScreenState extends State<SpeechEngineScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _noSettings = false;

  void _checkAgain() => unawaited(context.read<AppState>().checkSpeech(again: true));

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkAgain);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkAgain();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    final opened = await widget.openSettings();
    if (mounted) setState(() => _noSettings = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = context.watch<AppState>();
    final status = state.speechStatus;
    final language = state.locale.languageCode;
    final engine = status?.engine;
    final problem = status == null ? null : speechProblemText(l, status);
    final steps = engine == null || status?.package == null ? const <String>[] : engine.steps(l, language);
    return SubScreen(
      title: l.speechEngine.toUpperCase(),
      children: [
        NeonPanel(
          accent: problem == null ? Cy.cyan : Cy.amber,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (status != null) ...[
                Text(
                  speechSummary(l, status),
                  style: CyType.body(size: 15, weight: FontWeight.w600, color: problem == null ? Cy.ink : Cy.amber),
                ),
                if (status.fewVoices) ...[const SizedBox(height: 8), SettingNote(l.speechFewVoices)],
                if (status.package != null && engine is UnknownEngine) ...[
                  const SizedBox(height: 8),
                  SettingNote(l.speechUnknownEngine),
                ],
                for (final step in steps) ...[const SizedBox(height: 8), _Step(step)],
                const SizedBox(height: 14),
              ],
              CyberButton(
                label: l.speechOpenSettings,
                icon: Icons.record_voice_over_outlined,
                style: CyberButtonStyle.ghost,
                dense: true,
                onPressed: _openSettings,
              ),
              if (_noSettings) ...[const SizedBox(height: 8), SettingNote(l.speechNoSettings)],
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionHeader(l.speechRecommended, accent: Cy.cyan),
        NeonPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, candidate) in speechEngines.indexed) ...[
                if (i > 0) const RowRule(),
                _EngineEntry(engine: candidate, inUse: candidate.package == status?.package),
              ],
              const RowRule(),
              SettingNote(l.speechStepChoose),
            ],
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 7, right: 8),
        child: Container(width: 4, height: 4, color: Cy.cyanDim),
      ),
      Expanded(
        child: Text(text, style: CyType.body(size: 14, color: Cy.ink, height: 1.4)),
      ),
    ],
  );
}

class _EngineEntry extends StatelessWidget {
  const _EngineEntry({required this.engine, required this.inUse});

  final SpeechEngine engine;
  final bool inUse;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final store = engine.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(engine.name, style: CyType.body(size: 15, weight: FontWeight.w600)),
            ),
            if (inUse) ...[const SizedBox(width: 8), CyberTag(l.speechInUse, color: Cy.green)],
          ],
        ),
        const SizedBox(height: 2),
        SettingNote(engine.about(l)),
        if (store != null && !inUse) ...[const SizedBox(height: 6), LinkRow(label: l.speechGetFdroid, url: store)],
      ],
    );
  }
}

/// The row in Settings → Audio that leads to [SpeechEngineScreen], saying how
/// speech stands.
class SpeechEngineRow extends StatelessWidget {
  const SpeechEngineRow({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final status = context.select<AppState, SpeechStatus?>((s) => s.speechStatus);
    final problem = status?.problem != null;
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SpeechEngineScreen())),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.speechEngine, style: CyType.body(size: 15, weight: FontWeight.w600)),
                  if (status != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      speechSummary(l, status),
                      style: CyType.body(size: 12, color: problem ? Cy.amber : Cy.cyan, height: 1.3),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: Cy.inkDim),
          ],
        ),
      ),
    );
  }
}

/// The launch alert for [status]'s problem: set it up now, or not now. Either
/// way, and dismissed any other way, it is not raised again; Settings keeps
/// showing it.
Future<void> showSpeechNotice(BuildContext context, SpeechStatus status) {
  final l = L.of(context);
  final state = context.read<AppState>();
  final navigator = Navigator.of(context);
  return showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      backgroundColor: Colors.transparent,
      child: NeonPanel(
        accent: Cy.amber,
        lit: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.speechEngine.toUpperCase(), style: CyType.display(size: 16, color: Cy.amber)),
            const SizedBox(height: 12),
            Text(speechProblemText(l, status) ?? '', style: CyType.body(size: 14, color: Cy.ink, height: 1.4)),
            const SizedBox(height: 16),
            CyberButton(
              label: l.speechSetUp,
              dense: true,
              onPressed: () {
                Navigator.of(dialog).pop();
                unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SpeechEngineScreen())));
              },
            ),
            const SizedBox(height: 10),
            CyberButton(
              label: l.speechNotNow,
              style: CyberButtonStyle.ghost,
              dense: true,
              onPressed: () => Navigator.of(dialog).pop(),
            ),
          ],
        ),
      ),
    ),
  ).whenComplete(state.dismissSpeechNotice);
}
