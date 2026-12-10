import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/song.dart';
import '../l10n/l10n.dart';
import '../services/music_player.dart';
import '../services/narrator.dart';
import '../services/project_links.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../util/picked_text.dart';
import '../widgets/library_list.dart';
import '../widgets/panels.dart';
import 'song_library_screen.dart';

/// SONGS on the RIG screen: every song the phone can play, shipped and
/// imported, to share and remove. What a run plays is chosen in Settings →
/// Audio, through the song library there.
class SongsScreen extends StatefulWidget {
  const SongsScreen({super.key});

  @override
  State<SongsScreen> createState() => _SongsScreenState();
}

class _SongsScreenState extends State<SongsScreen> {
  bool _busy = false;

  /// The song being listened to, and how far through it, 0 to 1.
  String? _playing;
  double _heard = 0;
  StreamSubscription<SongProgress?>? _progress;

  // Held, not looked up: dispose has to stop a listen, and by then the tree
  // above may no longer be reachable.
  late final Narrator _narrator = context.read<AppState>().narrator;

  @override
  void initState() {
    super.initState();
    _progress = _narrator.songProgress.listen((p) {
      if (_playing == null || !mounted) return;
      // Played to its end: let go of the runner's audio again.
      if (p != null && p.share >= 0.999) {
        _togglePlay(_playing!);
        return;
      }
      if (p != null) setState(() => _heard = p.share);
    });
  }

  @override
  void dispose() {
    unawaited(_progress?.cancel());
    // A listen never outlasts the screen it was started from.
    if (_playing != null) unawaited(_narrator.previewSong(null));
    super.dispose();
  }

  void _togglePlay(String id) {
    final stop = _playing == id;
    setState(() {
      _playing = stop ? null : id;
      _heard = 0;
    });
    unawaited(_narrator.previewSong(stop ? null : id));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final imported = state.songRepository.importedIds;
    final l = L.of(context);
    return LibraryScreen(
      title: l.rigSongs,
      where: l.rigSongsWhere,
      items: [
        for (final song in state.songs)
          if (song.nameIn(state.locale.languageCode) case final name)
            LibraryItem(
              leading: Icon(Icons.graphic_eq, size: 22, color: Cy.magenta),
              title: name,
              lines: [if (song.author == null) songLength(song) else '${l.songBy(song.author!)} · ${songLength(song)}'],
              tag: imported.contains(song.id) ? l.packImported : null,
              tagColor: Cy.green,
              onPlay: () => _togglePlay(song.id),
              playTooltip: _playing == song.id ? l.songStopTooltip(name) : l.songPlayTooltip(name),
              playing: _playing == song.id ? _heard : null,
              onExport: _busy ? null : () => _export(state, song, name),
              exportTooltip: l.songExportTooltip(name),
              onRemove: imported.contains(song.id) && !_busy ? () => _remove(state, song, name) : null,
              removeTooltip: l.songRemoveTooltip(name),
            ),
      ],
      note: l.songExplainer,
      submit: ProjectLinks.submitSong,
      submitLabel: l.contributeSong,
      actions: [
        CyberButton(
          label: _busy ? l.working : l.songImport,
          icon: Icons.library_music_outlined,
          style: CyberButtonStyle.ghost,
          dense: true,
          onPressed: _busy ? null : () => _import(state),
        ),
      ],
    );
  }

  /// Hands the song's file to the share sheet as it is stored: a shipped one
  /// too, as a start for writing one's own.
  Future<void> _export(AppState state, Song song, String name) async {
    final source = await state.songRepository.sourceOf(song.id);
    if (source == null || !mounted) return;
    await shareJson(context, name: song.id, source: source, subject: l10n.songShareSubject(name));
  }

  Future<void> _remove(AppState state, Song song, String name) async {
    setState(() => _busy = true);
    try {
      await state.removeSong(song.id);
      if (mounted) sayOnLibrary(context, l10n.songRemoved(name));
    } on Object catch (e) {
      if (mounted) sayOnLibrary(context, l10n.importFailed('$e'), bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Brings in a song file written in the app's own format (docs/SONGS.md),
  /// through the system file picker, as themes and packs come in.
  Future<void> _import(AppState state) async {
    setState(() => _busy = true);
    try {
      // Permissive, as for packs: some document providers do not tag .json.
      final picked = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(label: l10n.songFileType, extensions: ['json'], mimeTypes: ['application/json']),
        ],
      );
      if (picked == null) return;
      if (await picked.length() > Song.maxBytes) throw const SongFormatException('The file is too large for a song');
      final song = await state.importSong(await readPickedText(picked));
      if (mounted) {
        sayOnLibrary(
          context,
          l10n.songImported(song.nameIn(state.locale.languageCode)),
          action: openAction(context, l10n.songImportedChoose, (_) => const SongLibraryScreen()),
        );
      }
    } on SongFormatException catch (e) {
      if (mounted) sayOnLibrary(context, e.message, bad: true);
    } on Object catch (e) {
      if (mounted) sayOnLibrary(context, l10n.importFailed('$e'), bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
