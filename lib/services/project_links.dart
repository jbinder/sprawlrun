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

  /// The [voices] form, empty.
  static final Uri voicesForm = Uri.https('github.com', '$_repo/issues/new', {'template': 'voice_names.yml'});

  /// The form for sending in the voice names of a speech engine the app does not
  /// know, filled in so that it only needs submitting. GitHub refuses a very
  /// long address, so [names] are kept, in order, while they fit in
  /// [maxVoicesLink] characters, and a last line says how many are missing.
  static Uri voices({required String engine, required List<String> names}) {
    Uri link(int count) => Uri.https('github.com', '$_repo/issues/new', {
      ...voicesForm.queryParameters,
      'title': 'Voices: $engine',
      'engine': engine,
      'voices': [
        ...names.take(count),
        if (count < names.length) '... and ${names.length - count} more',
      ].join('\n'),
    });
    var left = maxVoicesLink - link(0).toString().length;
    var count = 0;
    for (final name in names) {
      left -= Uri.encodeQueryComponent('$name\n').length;
      if (left < 0) break;
      count++;
    }
    return link(count);
  }

  /// The longest [voices] gets, well under the 8 KB where GitHub gives up.
  static const maxVoicesLink = 6000;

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
