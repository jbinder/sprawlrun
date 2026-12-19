import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where Settings → Contribute leads, on GitHub.
///
/// [bug] and [idea] open the issue forms in `.github/ISSUE_TEMPLATE/`, with
/// what the app already knows filled in by the id of each form field, so the
/// runner is not sent to the bottom of Settings to look up the version.
/// `contribute_test` checks those files and ids are still there.
class ProjectLinks {
  ProjectLinks._();

  static const String _repo = '/jbinder/sprawlrun';

  static final Uri contributing = Uri.https('github.com', '$_repo/blob/main/CONTRIBUTING.md');

  /// The form for suggesting a track or album for [findMusic].
  static final Uri suggestMusic = Uri.https('github.com', '$_repo/issues/new', {'template': 'music_suggestion.yml'});

  /// The form for sending in a colour theme to ship with the app.
  static final Uri submitTheme = Uri.https('github.com', '$_repo/issues/new', {'template': 'theme_submission.yml'});

  /// The form for sending in a mission pack to ship with the app.
  static final Uri submitPack = Uri.https('github.com', '$_repo/issues/new', {'template': 'pack_submission.yml'});

  /// The form for sending in a song for the app's synths to ship with it.
  static final Uri submitSong = Uri.https('github.com', '$_repo/issues/new', {'template': 'song_submission.yml'});

  /// Where to get music for a folder. The browser goes there; the app does not.
  static final Uri findMusic = Uri.https('github.com', '$_repo/blob/main/docs/FIND_MUSIC.md');

  static Uri bug({String? version, String? language}) => Uri.https('github.com', '$_repo/issues/new', {
    'template': 'bug_report.yml',
    'version': ?version,
    'language': ?language,
  });

  /// The GitHub release of one version, with its full notes.
  static Uri release(String version) => Uri.https('github.com', '$_repo/releases/tag/v$version');

  /// Every release, newest first.
  static final Uri releases = Uri.https('github.com', '$_repo/releases');

  static final Uri idea = Uri.https('github.com', '$_repo/issues/new', {'template': 'feature_request.yml'});
}

/// Hands [url] to the phone's browser, answering whether one took it.
///
/// The browser does the fetching: the app still has no `INTERNET` permission,
/// and this is an intent rather than `url_launcher` so that it stays free of
/// one more plugin to check for proprietary code.
/// Opens Android's text-to-speech settings, where the engine is chosen and
/// some download their voices. False where the phone would not.
Future<bool> openSpeechSettings() async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  const channel = MethodChannel('io.github.jbinder.sprawlrun/notifications');
  try {
    return await channel.invokeMethod<bool>('openSpeechSettings') ?? false;
  } on PlatformException catch (e) {
    debugPrint('openSpeechSettings failed: $e');
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> openInBrowser(Uri url) async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  const channel = MethodChannel('io.github.jbinder.sprawlrun/notifications');
  try {
    return await channel.invokeMethod<bool>('openLink', {'url': url.toString()}) ?? false;
  } on PlatformException catch (e) {
    debugPrint('openLink failed: $e');
    return false;
  } on MissingPluginException {
    return false;
  }
}
