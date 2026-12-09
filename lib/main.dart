import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/mission_repository.dart';
import 'data/profile_repository.dart';
import 'data/run_repository.dart';
import 'data/song_repository.dart';
import 'services/music_folder.dart';
import 'services/backup_folder.dart';
import 'services/battery_optimization.dart';
import 'services/location_service.dart';
import 'services/music_player.dart';
import 'services/narrator.dart';
import 'services/signal_scheduler.dart';
import 'services/step_source.dart';
import 'services/run_engine.dart';
import 'state/app_state.dart';
import 'theme/cyber_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(cyberOverlayStyle);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);

  final documents = await getApplicationDocumentsDirectory();
  final root = Directory('${documents.path}/sprawlrun');
  await root.create(recursive: true);

  // One for the player and Settings both, so a song imported a moment ago
  // plays on the next run.
  final songs = SongRepository(importDir: Directory('${root.path}/songs'));
  // Before anything plays, so an update's changed sounds are heard.
  await AudioNarrator.clearSoundCache();
  final narrator = AudioNarrator(music: RunMusicPlayer(songs: LiveMusicPlayer(songs), files: FolderMusicPlayer()));
  final appState = AppState(
    profiles: ProfileRepository(root),
    runs: RunRepository(Directory('${root.path}/runs')),
    // Side-loaded mission packs land here; see docs/MISSION_PACKS.md.
    missions: MissionRepository(externalDir: Directory('${root.path}/mission_packs')),
    narrator: narrator,
    songRepository: songs,
    musicFolder: MusicFolder.platform(),
    signals: SignalScheduler.platform(),
    backupFolder: BackupFolder.platform(),
    stepSetup: StepSetup.platform(),
    battery: BatteryOptimization.platform(),
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appState),
        ChangeNotifierProvider(
          create: (_) => RunEngine(narrator: narrator, location: GpsLocationSource(), stepSource: SensorStepSource()),
        ),
      ],
      child: const SprawlRunApp(),
    ),
  );

  // Loading after the first frame means the runner sees the app's own shell
  // booting rather than a white rectangle.
  await appState.load();
}
