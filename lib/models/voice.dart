/// Whose voice a character's is, for casting one of the phone's voices.
enum VoiceGender { male, female }

/// How a character sounds, as a mission pack describes them in its `voices`
/// block (docs/MISSION_PACKS.md). Nothing here names a speech engine: identity
/// is carried by pitch and pace, which every engine supports, and fitted to
/// the phone's engine where the line is spoken (`SpeechEngine.fitPitch`); the
/// gender and accent only choose among the voices the phone happens to have.
class VoiceProfile {
  const VoiceProfile({
    this.pitch = 1.0,
    this.rateScale = 1.0,
    this.gender,
    this.accent,
    this.say,
    this.colour,
  });

  /// 1 is the voice's natural pitch.
  final double pitch;

  /// Multiplied against the runner's configured speech rate; `pace` in a pack.
  final double rateScale;

  /// Whose voice it is: a character is given a system voice of their own
  /// gender where the phone's voices can be told apart. Null for a neutral
  /// voice, which takes whatever is left.
  final VoiceGender? gender;

  /// A region, lower case (`gb`), whose voices are preferred where the phone
  /// has one; null for no preference.
  final String? accent;

  /// How the name is said where the app says it ("Incoming: …"), when the
  /// written name would be misread. Null to say the name.
  final String? say;

  /// The palette role the speaker is drawn in (`Cy.role`); null for ink.
  final String? colour;

  /// A speaker nobody described.
  static const neutral = VoiceProfile();

  /// The app's own readout voice, the only one written here: it speaks the
  /// app's lines, which belong to no pack.
  static const system = VoiceProfile(pitch: 1.15, rateScale: 1.02, gender: VoiceGender.female, colour: 'dim');

  /// The words a pack may give for `pitch`, and what each stands for.
  static const pitchWords = {'very low': 0.6, 'low': 0.8, 'normal': 1.0, 'high': 1.2, 'very high': 1.4};

  /// The words a pack may give for `pace`, and what each stands for.
  static const paceWords = {'very slow': 0.75, 'slow': 0.87, 'normal': 1.0, 'fast': 1.15, 'very fast': 1.3};

  /// The words a pack may give for `gender`.
  static const genderWords = {'female': VoiceGender.female, 'male': VoiceGender.male, 'neutral': null};

  /// The palette roles a pack may name as `colour`.
  static const colours = ['amber', 'cyan', 'magenta', 'green', 'red', 'ink', 'dim'];

  /// The fields a voice may have.
  static const fields = ['gender', 'pitch', 'pace', 'accent', 'say', 'colour'];

  /// The lowest and highest number `pitch` and `pace` take.
  static const lowest = 0.5, highest = 2.0;

  /// A voice as a pack's `voices` block gives it, read leniently: a field
  /// that is not valid is left at its default, so a bad one costs that
  /// field, never the pack. The importer refuses it with a reason instead
  /// ([problem]).
  factory VoiceProfile.fromJson(Map<String, dynamic> json) => VoiceProfile(
    pitch: _scale(json['pitch'], pitchWords) ?? 1.0,
    rateScale: _scale(json['pace'], paceWords) ?? 1.0,
    gender: genderWords[_word(json['gender'])],
    accent: _accent(json['accent']),
    say: switch (json['say']) {
      final String s when s.trim().isNotEmpty => s.trim(),
      _ => null,
    },
    colour: colours.contains(_word(json['colour'])) ? _word(json['colour']) : null,
  );

  /// The first field of [raw] that is not a valid voice, as its name, or the
  /// empty string when [raw] is not an object; null for a valid voice.
  static String? problem(Object? raw) {
    if (raw is! Map) return '';
    for (final MapEntry(:key, :value) in raw.entries) {
      final ok = switch (key) {
        'gender' => genderWords.containsKey(_word(value)),
        'pitch' => _scale(value, pitchWords) != null,
        'pace' => _scale(value, paceWords) != null,
        'accent' => _accent(value) != null,
        'say' => value is String && value.trim().isNotEmpty,
        'colour' => colours.contains(_word(value)),
        _ => false,
      };
      if (!ok) return '$key';
    }
    return null;
  }

  /// "Very-Low" and "very_low" read as "very low".
  static String? _word(Object? raw) =>
      raw is String ? raw.trim().toLowerCase().replaceAll(RegExp(r'[-_\s]+'), ' ') : null;

  static double? _scale(Object? raw, Map<String, double> words) => switch (raw) {
    final num n when n >= lowest && n <= highest => n.toDouble(),
    final String s => words[_word(s)],
    _ => null,
  };

  static String? _accent(Object? raw) {
    final code = raw is String ? raw.trim().toLowerCase() : '';
    return RegExp(r'^[a-z]{2}$').hasMatch(code) ? code : null;
  }

  @override
  bool operator ==(Object other) =>
      other is VoiceProfile &&
      other.pitch == pitch &&
      other.rateScale == rateScale &&
      other.gender == gender &&
      other.accent == accent &&
      other.say == say &&
      other.colour == colour;

  @override
  int get hashCode => Object.hash(pitch, rateScale, gender, accent, say, colour);
}
