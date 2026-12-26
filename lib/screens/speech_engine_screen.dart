import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/mission.dart';
import '../services/narrator.dart';
import '../services/project_links.dart';
import '../services/speech_check.dart';
import '../services/speech_engines/speech_engines.dart';
import '../services/voice_preview.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../widgets/speaker_colour.dart';
import '../theme/cyber_theme.dart';
import '../widgets/open_link.dart';
import '../widgets/panels.dart';
import '../widgets/progress.dart';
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
/// what to do about it in the engine in use, every character's voice to hear,
/// and the engines the app suggests, best first. Checks again on opening and whenever the runner comes back from
/// another app, where they will have done what it said.
class SpeechEngineScreen extends StatefulWidget {
  const SpeechEngineScreen({super.key, this.openSettings = openSpeechSettings, this.openLink = openInBrowser});

  final Future<bool> Function() openSettings;
  final Future<bool> Function(Uri url) openLink;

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
    final engine = status?.engine;
    final problem = status == null ? null : speechProblemText(l, status);
    final steps = status?.steps(l) ?? const <String>[];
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
                // Not where the engine has no more voices to offer.
                if (status.fewVoices && steps.isNotEmpty) ...[const SizedBox(height: 8), SettingNote(l.speechFewVoices)],
                if (status.package != null && engine is UnknownEngine) ...[
                  const SizedBox(height: 8),
                  SettingNote(l.speechUnknownEngine),
                  if (status.voiceNames.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    CyberButton(
                      label: l.speechSendVoices,
                      icon: Icons.open_in_new,
                      style: CyberButtonStyle.ghost,
                      dense: true,
                      onPressed: () => openLinkOrSay(
                        context,
                        ProjectLinks.voices(engine: engine.package, names: status.voiceNames),
                        open: widget.openLink,
                        shown: ProjectLinks.voicesForm,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SettingNote(l.speechSendVoicesNote),
                  ],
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
        const _VoicePreview(),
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

/// Every character of the packs on OPS saying a line, one after another, in
/// the voice they have on a run, with who is speaking and how far it has got.
/// Leaving the page stops it.
class _VoicePreview extends StatefulWidget {
  const _VoicePreview();

  @override
  State<_VoicePreview> createState() => _VoicePreviewState();
}

class _VoicePreviewState extends State<_VoicePreview> {
  late final Narrator _narrator = context.read<AppState>().narrator;
  List<StoryLine>? _lines;
  int _at = 0;
  StreamSubscription<NarrationEvent>? _events;

  Future<void> _play() async {
    final state = context.read<AppState>();
    final lines = voiceCheckLines(
      castOf(state.visiblePacks, state.voiceCast),
      state.voiceCast,
      said: L.of(context),
      language: state.locale.languageCode,
    );
    // Never awaited: cancelling a broadcast subscription can hang a test.
    unawaited(_events?.cancel());
    _events = _narrator.events.listen((event) {
      final at = lines.indexWhere((line) => identical(line, event.line));
      if (at >= 0 && mounted) setState(() => _at = at);
    });
    setState(() {
      _lines = lines;
      _at = 0;
    });
    await _narrator.speakBeat(lines, announce: false);
    if (mounted && identical(_lines, lines)) _done();
  }

  void _stop() {
    unawaited(_narrator.stopAll());
    _done();
  }

  void _done() {
    unawaited(_events?.cancel());
    _events = null;
    setState(() => _lines = null);
  }

  @override
  void dispose() {
    if (_lines != null) unawaited(_narrator.stopAll());
    unawaited(_events?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final lines = _lines;
    return NeonPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CyberButton(
            label: lines == null ? l.speechHearVoices : l.speechStopVoices,
            icon: lines == null ? Icons.play_arrow : Icons.stop,
            style: CyberButtonStyle.ghost,
            dense: true,
            onPressed: lines == null ? _play : _stop,
          ),
          const SizedBox(height: 8),
          if (lines == null)
            SettingNote(l.speechHearVoicesNote)
          else ...[
            Text(
              lines[_at].speaker,
              style: CyType.display(size: 16, color: speakerColour(context, lines[_at])),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ThinBar(progress: (_at + 1) / lines.length, color: Cy.cyan, height: 4),
                ),
                const SizedBox(width: 10),
                Text(l.speechVoiceProgress(_at + 1, lines.length), style: CyType.mono(size: 11, color: Cy.inkDim)),
              ],
            ),
          ],
        ],
      ),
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

/// The launch alert for [status]: its problem, to set up now or not now, or
/// else its engine's notice, to see the options or keep it. Either way it is
/// not raised again until the runner changes engine; Settings keeps showing it.
///
/// The check behind it takes a moment, so it can land under a finger already on
/// its way to the home screen. Hence a tap beside it does nothing, and it takes
/// no answer at all until [SpeechNotice.settle] has passed.
Future<void> showSpeechNotice(BuildContext context, SpeechStatus status) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => SpeechNotice(status),
).whenComplete(context.read<AppState>().dismissSpeechNotice);

/// What [showSpeechNotice] shows.
class SpeechNotice extends StatefulWidget {
  const SpeechNotice(this.status, {super.key});

  final SpeechStatus status;

  /// How long it is on screen before it can be answered.
  static const settle = Duration(milliseconds: 800);

  @override
  State<SpeechNotice> createState() => _SpeechNoticeState();
}

class _SpeechNoticeState extends State<SpeechNotice> {
  bool _settled = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(SpeechNotice.settle, () => setState(() => _settled = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final problem = speechProblemText(l, widget.status);
    final navigator = Navigator.of(context);
    return PopScope(
      canPop: _settled,
      child: AbsorbPointer(
        absorbing: !_settled,
        child: Dialog(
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
                Text(
                  problem ?? widget.status.engine.notice(l) ?? '',
                  style: CyType.body(size: 14, color: Cy.ink, height: 1.4),
                ),
                const SizedBox(height: 16),
                CyberButton(
                  label: problem == null ? l.speechSeeOptions : l.speechSetUp,
                  dense: true,
                  onPressed: () {
                    navigator.pop();
                    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SpeechEngineScreen())));
                  },
                ),
                const SizedBox(height: 10),
                CyberButton(
                  label: problem == null ? l.speechKeepEngine : l.speechNotNow,
                  style: CyberButtonStyle.ghost,
                  dense: true,
                  onPressed: navigator.pop,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
