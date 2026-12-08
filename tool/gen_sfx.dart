// Synthesises every sound effect shipped in assets/sfx/.
//
// The app is fully offline and ships no licensed audio, so the whole SFX bed is
// generated from first principles here. Re-run after editing:
//
//     dart run tool/gen_sfx.dart
//
// Output: 16-bit mono 44.1 kHz WAV, which just_audio plays on every platform.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const int kSampleRate = 44100;

void main(List<String> args) {
  final outDir = Directory(args.isNotEmpty ? args.first : 'assets/sfx');
  outDir.createSync(recursive: true);

  final bank = <String, List<double>>{
    'ui_tap': uiTap(),
    'ui_back': uiBack(),
    'comm_open': commOpen(),
    'comm_close': commClose(),
    'objective': objective(),
    'alert': alert(),
    'chase_start': chaseStart(),
    'chase_clear': chaseClear(),
    'chase_failed': chaseFailed(),
    'glitch': glitch(),
    'unlock': unlock(),
    'goal_reached': goalReached(),
    'mission_success': missionSuccess(),
    'mission_fail': missionFail(),
    'heartbeat': heartbeat(),
    'drone': drone(),
    'bell_toll': bellToll(),
    'whispers': whispers(),
  };

  // SAMHAIN PROTOCOL's versions of shipped effects, played in their place
  // while the season is in force. The list must match `Season.sfxVariants`.
  final samhain = <String, List<double>>{
    'drone': samhainDrone(),
    'comm_open': samhainCommOpen(),
    'comm_close': samhainCommClose(),
    'chase_start': samhainChaseStart(),
    'chase_clear': samhainChaseClear(),
    'goal_reached': samhainGoalReached(),
    'unlock': samhainUnlock(),
    'mission_success': samhainMissionSuccess(),
  };

  // RAUHNACHT's, the same way. The list must match `Season.sfxVariants` too.
  final rauhnacht = <String, List<double>>{
    'drone': rauhnachtDrone(),
    'comm_open': rauhnachtCommOpen(),
    'comm_close': rauhnachtCommClose(),
    'chase_start': rauhnachtChaseStart(),
    'chase_clear': rauhnachtChaseClear(),
    'goal_reached': rauhnachtGoalReached(),
    'unlock': rauhnachtUnlock(),
    'mission_success': rauhnachtMissionSuccess(),
  };

  void write(Directory dir, Map<String, List<double>> sounds) {
    dir.createSync(recursive: true);
    sounds.forEach((name, samples) {
      final file = File('${dir.path}/$name.wav');
      file.writeAsBytesSync(encodeWav(normalise(samples, 0.89)));
      final seconds = (samples.length / kSampleRate).toStringAsFixed(2);
      stdout.writeln('  ${file.path.padRight(42)} ${seconds}s');
    });
  }

  write(outDir, bank);
  write(Directory('${outDir.path}/samhain'), samhain);
  write(Directory('${outDir.path}/rauhnacht'), rauhnacht);
  stdout.writeln('Generated ${bank.length + samhain.length + rauhnacht.length} sounds.');
}

// ---------------------------------------------------------------------------
// Sound designs
// ---------------------------------------------------------------------------

/// Dry, short blip. Every button in the UI.
List<double> uiTap() {
  final buf = Buffer(0.06);
  buf.add(square(freq: 1180, duration: 0.035), env: perc(0.001, 0.035));
  buf.add(noise(0.012, seed: 7), env: perc(0.0005, 0.012), gain: 0.25);
  return buf.samples;
}

/// Descending sibling of [uiTap] for "back"/dismiss gestures.
List<double> uiBack() {
  final buf = Buffer(0.08);
  buf.add(sweepSquare(from: 900, to: 420, duration: 0.055), env: perc(0.001, 0.055));
  return buf.samples;
}

/// Squelch-open. Fires just before any voice line so the runner has a
/// half-second of warning that their music is about to drop out.
List<double> commOpen() {
  final buf = Buffer(0.32);
  buf.add(noise(0.05, seed: 11, lowpass: 0.35), env: perc(0.002, 0.05), gain: 0.5);
  buf.add(sweepSquare(from: 720, to: 1560, duration: 0.09), env: perc(0.003, 0.09), gain: 0.35, at: 0.03);
  buf.add(sine(freq: 1860, duration: 0.05), env: perc(0.002, 0.05), gain: 0.18, at: 0.13);
  buf.add(sine(freq: 2480, duration: 0.06), env: perc(0.002, 0.06), gain: 0.14, at: 0.18);
  return buf.samples;
}

/// Squelch-close. Signals "channel down, your music is coming back".
List<double> commClose() {
  final buf = Buffer(0.26);
  buf.add(sweepSquare(from: 1560, to: 480, duration: 0.1), env: perc(0.002, 0.1), gain: 0.3);
  buf.add(noise(0.08, seed: 23, lowpass: 0.25), env: perc(0.002, 0.08), gain: 0.35, at: 0.06);
  return buf.samples;
}

/// Bright three-note data chime — objective logged, intel acquired.
List<double> objective() {
  final buf = Buffer(0.5);
  const notes = [880.0, 1318.5, 1760.0];
  for (var i = 0; i < notes.length; i++) {
    buf.add(
      square(freq: notes[i], duration: 0.16, pulseWidth: 0.35),
      env: perc(0.004, 0.16),
      gain: 0.32,
      at: i * 0.075,
    );
    buf.add(sine(freq: notes[i] * 2, duration: 0.14), env: perc(0.004, 0.14), gain: 0.1, at: i * 0.075);
  }
  return buf.samples;
}

/// Two-pulse warning klaxon. Something is about to go wrong.
List<double> alert() {
  final buf = Buffer(0.85);
  for (var i = 0; i < 2; i++) {
    final at = i * 0.36;
    buf.add(square(freq: 622, duration: 0.24, pulseWidth: 0.5), env: adsr(0.01, 0.05, 0.7, 0.12, 0.24), gain: 0.3, at: at);
    buf.add(square(freq: 932, duration: 0.24, pulseWidth: 0.5), env: adsr(0.01, 0.05, 0.7, 0.12, 0.24), gain: 0.18, at: at);
  }
  return buf.samples;
}

/// Rising threat sting. Plays the instant a chase segment opens.
List<double> chaseStart() {
  final buf = Buffer(1.6);
  buf.add(sweepSaw(from: 110, to: 900, duration: 1.25), env: adsr(0.05, 0.2, 0.85, 0.3, 1.25), gain: 0.32);
  buf.add(sweepSaw(from: 111.6, to: 907, duration: 1.25), env: adsr(0.05, 0.2, 0.85, 0.3, 1.25), gain: 0.26);
  buf.add(sine(freq: 55, duration: 1.4), env: adsr(0.02, 0.4, 0.6, 0.5, 1.4), gain: 0.4);
  buf.add(noise(1.1, seed: 31, lowpass: 0.12), env: adsr(0.3, 0.4, 0.7, 0.3, 1.1), gain: 0.18, at: 0.2);
  buf.add(square(freq: 1244, duration: 0.12), env: perc(0.002, 0.12), gain: 0.22, at: 1.3);
  return buf.samples;
}

/// Warm falling resolve. You outran it.
List<double> chaseClear() {
  final buf = Buffer(1.3);
  const notes = [1174.7, 880.0, 587.3, 440.0];
  for (var i = 0; i < notes.length; i++) {
    buf.add(sine(freq: notes[i], duration: 0.6), env: perc(0.006, 0.6), gain: 0.3, at: i * 0.1);
    buf.add(sine(freq: notes[i] * 1.5, duration: 0.5), env: perc(0.006, 0.5), gain: 0.09, at: i * 0.1);
  }
  buf.add(sine(freq: 220, duration: 0.7), env: perc(0.02, 0.7), gain: 0.25, at: 0.4);
  return buf.samples;
}

/// Sour, detuned stab. They caught up with you.
List<double> chaseFailed() {
  final buf = Buffer(1.2);
  buf.add(sweepSaw(from: 320, to: 90, duration: 0.9), env: adsr(0.005, 0.2, 0.5, 0.4, 0.9), gain: 0.3);
  buf.add(sweepSaw(from: 331, to: 86, duration: 0.9), env: adsr(0.005, 0.2, 0.5, 0.4, 0.9), gain: 0.28);
  buf.add(noise(0.35, seed: 41, lowpass: 0.5), env: perc(0.002, 0.35), gain: 0.22);
  return buf.samples;
}

/// Bitcrushed noise tear. Used for interference, transitions, ICE contact.
List<double> glitch() {
  final buf = Buffer(0.55);
  final rnd = Random(97);
  var t = 0.0;
  while (t < 0.45) {
    final slice = 0.012 + rnd.nextDouble() * 0.05;
    if (rnd.nextDouble() > 0.32) {
      final crushed = bitcrush(noise(slice, seed: rnd.nextInt(9999), lowpass: 0.3 + rnd.nextDouble() * 0.6), 4);
      buf.add(crushed, env: perc(0.001, slice), gain: 0.2 + rnd.nextDouble() * 0.35, at: t);
      if (rnd.nextBool()) {
        buf.add(square(freq: 200 + rnd.nextDouble() * 2400, duration: slice), env: perc(0.001, slice), gain: 0.14, at: t);
      }
    }
    t += slice;
  }
  return buf.samples;
}

/// Achievement unlocked — ascending pentatonic bell.
List<double> unlock() {
  final buf = Buffer(1.5);
  const notes = [523.3, 659.3, 784.0, 1046.5, 1318.5];
  for (var i = 0; i < notes.length; i++) {
    final at = i * 0.085;
    buf.add(sine(freq: notes[i], duration: 1.0), env: perc(0.004, 1.0), gain: 0.26, at: at);
    buf.add(sine(freq: notes[i] * 2.01, duration: 0.6), env: perc(0.004, 0.6), gain: 0.09, at: at);
    buf.add(sine(freq: notes[i] * 3.02, duration: 0.35), env: perc(0.004, 0.35), gain: 0.04, at: at);
  }
  return buf.samples;
}

/// The moment the run target is met — short, bright, unmistakable.
List<double> goalReached() {
  final buf = Buffer(1.0);
  const notes = [659.3, 880.0, 1318.5];
  for (var i = 0; i < notes.length; i++) {
    buf.add(square(freq: notes[i], duration: 0.5, pulseWidth: 0.4), env: perc(0.004, 0.5), gain: 0.24, at: i * 0.09);
    buf.add(sine(freq: notes[i], duration: 0.7), env: perc(0.004, 0.7), gain: 0.2, at: i * 0.09);
  }
  return buf.samples;
}

/// Mission complete fanfare — major-ish, synthetic, triumphant but cold.
List<double> missionSuccess() {
  final buf = Buffer(2.4);
  const chord = [
    [261.6, 0.0],
    [392.0, 0.11],
    [523.3, 0.22],
    [659.3, 0.33],
    [784.0, 0.44],
    [1046.5, 0.55],
  ];
  for (final entry in chord) {
    final f = entry[0];
    final at = entry[1];
    buf.add(saw(freq: f, duration: 1.6), env: adsr(0.01, 0.25, 0.45, 0.9, 1.6), gain: 0.15, at: at);
    buf.add(sine(freq: f, duration: 1.7), env: adsr(0.01, 0.3, 0.5, 1.0, 1.7), gain: 0.17, at: at);
  }
  buf.add(sine(freq: 130.8, duration: 2.0), env: adsr(0.01, 0.4, 0.5, 1.2, 2.0), gain: 0.3);
  buf.add(noise(0.25, seed: 5, lowpass: 0.9), env: perc(0.002, 0.25), gain: 0.12);
  return buf.samples;
}

/// Mission failed — the lights going out.
List<double> missionFail() {
  final buf = Buffer(2.2);
  buf.add(sweepSaw(from: 220, to: 55, duration: 1.8), env: adsr(0.02, 0.3, 0.6, 0.8, 1.8), gain: 0.26);
  buf.add(sweepSaw(from: 226, to: 52, duration: 1.8), env: adsr(0.02, 0.3, 0.6, 0.8, 1.8), gain: 0.24);
  buf.add(sine(freq: 61.7, duration: 2.0), env: adsr(0.05, 0.5, 0.5, 1.0, 2.0), gain: 0.3, at: 0.15);
  buf.add(noise(0.6, seed: 61, lowpass: 0.15), env: perc(0.05, 0.6), gain: 0.15, at: 0.05);
  return buf.samples;
}

/// Double thump. Layered under high-pressure moments.
List<double> heartbeat() {
  final buf = Buffer(1.1);
  for (final at in [0.0, 0.3]) {
    buf.add(sweepSine(from: 88, to: 42, duration: 0.22), env: perc(0.004, 0.22), gain: at == 0.0 ? 0.55 : 0.42, at: at);
  }
  return buf.samples;
}

/// Six-second loopable ambient bed: detuned sub-saws plus filtered wind.
/// Played at low volume under the run HUD when the runner has no music of
/// their own.
List<double> drone() {
  const dur = 6.0;
  final buf = Buffer(dur);
  for (final f in [55.0, 55.4, 82.5, 110.3]) {
    buf.add(saw(freq: f, duration: dur), env: adsr(1.2, 0.5, 0.9, 1.5, dur), gain: 0.09);
  }
  buf.add(noise(dur, seed: 77, lowpass: 0.05), env: adsr(1.5, 0.5, 0.9, 1.5, dur), gain: 0.12);
  // Slow pulsing overtone so the bed never sits completely still.
  final pulse = List<double>.generate(_n(dur), (i) {
    final t = i / kSampleRate;
    final lfo = 0.5 + 0.5 * sin(2 * pi * 0.13 * t);
    return sin(2 * pi * 330 * t) * lfo * 0.035;
  });
  buf.add(pulse, env: adsr(1.5, 0.5, 0.9, 1.5, dur), gain: 1.0);
  return buf.samples;
}

/// One deep bell stroke, long decay. Inharmonic partials are what make a bell
/// read as a bell rather than an organ.
List<double> bellToll() {
  final buf = Buffer(4.0);
  buf.add(bell(freq: 98, duration: 4.0), gain: 0.6);
  buf.add(noise(0.03, seed: 3, lowpass: 0.6), env: perc(0.001, 0.03), gain: 0.2);
  return buf.samples;
}

/// Breath-shaped noise in syllable-length bursts: a crowd of voices just too
/// quiet to make out.
List<double> whispers() {
  const dur = 2.4;
  final buf = Buffer(dur);
  final rnd = Random(404);
  var t = 0.0;
  while (t < dur - 0.3) {
    final len = 0.08 + rnd.nextDouble() * 0.22;
    buf.add(hiss(len, seed: rnd.nextInt(9999)), env: adsr(len * 0.3, len * 0.2, 0.6, len * 0.4, len), gain: 0.25 + rnd.nextDouble() * 0.4, at: t);
    t += len * (0.5 + rnd.nextDouble() * 0.9);
  }
  return buf.samples;
}

// -- SAMHAIN PROTOCOL --------------------------------------------------------

/// The bed, haunted: wind that rises and falls, a sub drone a semitone apart,
/// a theremin that never settles on a note, and one far-off bell per loop.
List<double> samhainDrone() {
  const dur = 6.0;
  final buf = Buffer(dur);
  for (final f in [49.0, 51.9, 73.4]) {
    buf.add(sine(freq: f, duration: dur), env: adsr(1.2, 0.5, 0.9, 1.5, dur), gain: 0.16);
  }
  final wind = noise(dur, seed: 1031, lowpass: 0.04);
  final gust = List<double>.generate(wind.length, (i) {
    final t = i / kSampleRate;
    return wind[i] * (0.55 + 0.45 * sin(2 * pi * t / dur + 1.2));
  });
  buf.add(gust, env: adsr(1.5, 0.5, 0.9, 1.5, dur), gain: 0.5);
  buf.add(theremin(from: 392, to: 370, duration: 4.0, vibrato: 5.2, depth: 0.012), env: adsr(1.2, 0.5, 0.7, 1.6, 4.0), gain: 0.05, at: 1.0);
  buf.add(bell(freq: 196, duration: 2.6), gain: 0.06, at: 2.6);
  return buf.samples;
}

/// Squelch-open, haunted: a theremin glides up out of static.
List<double> samhainCommOpen() {
  final buf = Buffer(0.5);
  buf.add(noise(0.08, seed: 13, lowpass: 0.3), env: perc(0.002, 0.08), gain: 0.4);
  buf.add(theremin(from: 330, to: 990, duration: 0.36, vibrato: 7, depth: 0.02), env: adsr(0.03, 0.1, 0.8, 0.12, 0.36), gain: 0.4, at: 0.04);
  return buf.samples;
}

/// Squelch-close, haunted: the same theremin sinking away.
List<double> samhainCommClose() {
  final buf = Buffer(0.45);
  buf.add(theremin(from: 880, to: 260, duration: 0.32, vibrato: 7, depth: 0.02), env: adsr(0.01, 0.1, 0.8, 0.15, 0.32), gain: 0.38);
  buf.add(noise(0.08, seed: 29, lowpass: 0.25), env: perc(0.002, 0.08), gain: 0.3, at: 0.3);
  return buf.samples;
}

/// Something has your scent: an organ cluster swelling under a heartbeat, a
/// theremin climbing to a scream.
List<double> samhainChaseStart() {
  final buf = Buffer(1.8);
  for (final f in [73.4, 77.8, 110.0, 146.8, 155.6]) {
    buf.add(saw(freq: f, duration: 1.5), env: adsr(0.3, 0.2, 0.85, 0.4, 1.5), gain: 0.1);
  }
  for (final at in [0.0, 0.28, 0.75, 1.03]) {
    buf.add(sweepSine(from: 88, to: 42, duration: 0.2), env: perc(0.004, 0.2), gain: 0.4, at: at);
  }
  buf.add(theremin(from: 220, to: 1320, duration: 1.3, vibrato: 6, depth: 0.03), env: adsr(0.2, 0.3, 0.8, 0.3, 1.3), gain: 0.22, at: 0.3);
  return buf.samples;
}

/// Shaken off: three bells falling to rest.
List<double> samhainChaseClear() {
  final buf = Buffer(2.2);
  const notes = [987.8, 784.0, 587.3];
  for (var i = 0; i < notes.length; i++) {
    buf.add(bell(freq: notes[i], duration: 1.6), gain: 0.3, at: i * 0.16);
  }
  buf.add(sine(freq: 146.8, duration: 1.4), env: perc(0.05, 1.4), gain: 0.25, at: 0.45);
  return buf.samples;
}

/// Target met: a toll under a rising minor triad of bells.
List<double> samhainGoalReached() {
  final buf = Buffer(2.4);
  buf.add(bell(freq: 110, duration: 2.4), gain: 0.35);
  const notes = [659.3, 784.0, 987.8];
  for (var i = 0; i < notes.length; i++) {
    buf.add(bell(freq: notes[i], duration: 1.4), gain: 0.22, at: 0.1 + i * 0.1);
  }
  return buf.samples;
}

/// A music box, slightly warped: A minor, up and back.
List<double> samhainUnlock() {
  final buf = Buffer(1.8);
  const notes = [440.0, 523.3, 659.3, 880.0, 1046.5, 880.0];
  for (var i = 0; i < notes.length; i++) {
    final warp = 1 + 0.006 * sin(i * 2.1);
    buf.add(sine(freq: notes[i] * warp, duration: 0.9), env: perc(0.002, 0.9), gain: 0.26, at: i * 0.11);
    buf.add(sine(freq: notes[i] * warp * 4.01, duration: 0.25), env: perc(0.002, 0.25), gain: 0.05, at: i * 0.11);
  }
  return buf.samples;
}

/// Operation complete: an organ in D minor that lifts to D major as it holds.
List<double> samhainMissionSuccess() {
  final buf = Buffer(3.0);
  for (final f in [146.8, 220.0, 293.7, 440.0]) {
    buf.add(saw(freq: f, duration: 2.6), env: adsr(0.15, 0.3, 0.6, 1.0, 2.6), gain: 0.08);
    buf.add(sine(freq: f, duration: 2.6), env: adsr(0.15, 0.3, 0.7, 1.0, 2.6), gain: 0.12);
  }
  // The third: minor first, then the major one takes over.
  buf.add(sine(freq: 349.2, duration: 1.0), env: adsr(0.15, 0.2, 0.7, 0.5, 1.0), gain: 0.16);
  buf.add(sine(freq: 370.0, duration: 1.8), env: adsr(0.3, 0.3, 0.7, 1.0, 1.8), gain: 0.18, at: 0.9);
  buf.add(bell(freq: 587.3, duration: 2.0), gain: 0.2, at: 0.9);
  return buf.samples;
}

// -- RAUHNACHT -----------------------------------------------------------------

/// The bed, snowed in: wind in gusts over a low open fifth, a far sleigh bell
/// now and then, and one church bell a long way off per loop.
List<double> rauhnachtDrone() {
  const dur = 6.0;
  final buf = Buffer(dur);
  for (final f in [55.0, 82.4, 110.0]) {
    buf.add(sine(freq: f, duration: dur), env: adsr(1.2, 0.5, 0.9, 1.5, dur), gain: 0.14);
  }
  final wind = hiss(dur, seed: 1225);
  final gust = List<double>.generate(wind.length, (i) {
    final t = i / kSampleRate;
    return wind[i] * (0.35 + 0.65 * pow(0.5 + 0.5 * sin(2 * pi * t / dur * 2 + 0.4), 2));
  });
  buf.add(gust, env: adsr(1.5, 0.5, 0.9, 1.5, dur), gain: 0.32);
  buf.add(noise(dur, seed: 1226, lowpass: 0.03), env: adsr(1.5, 0.5, 0.9, 1.5, dur), gain: 0.35);
  buf.add(jingle(0.5, seed: 12), gain: 0.05, at: 1.4);
  buf.add(bell(freq: 146.8, duration: 2.8), gain: 0.07, at: 3.0);
  return buf.samples;
}

/// Channel open, wintered: three unhurried glockenspiel notes climbing a D
/// major chord (F♯–A–D), each left to ring under the next, over a faint
/// sprinkle of sleigh bells. Calm on purpose: it comes before every line.
List<double> rauhnachtCommOpen() {
  final buf = Buffer(1.0);
  buf.add(jingle(0.6, seed: 21, density: 0.3), gain: 0.14);
  const notes = [740.0, 880.0, 1174.7];
  const gain = [0.26, 0.27, 0.32];
  for (var i = 0; i < notes.length; i++) {
    final last = i == notes.length - 1;
    buf.add(glock(notes[i], last ? 0.6 : 0.45), gain: gain[i], at: i * 0.2);
  }
  return buf.samples;
}

/// Channel close, wintered: the glockenspiel settling back down, A–D, falling
/// away into the wind.
List<double> rauhnachtCommClose() {
  final buf = Buffer(0.85);
  const notes = [880.0, 587.3];
  for (var i = 0; i < notes.length; i++) {
    final last = i == notes.length - 1;
    buf.add(glock(notes[i], last ? 0.6 : 0.45), gain: last ? 0.3 : 0.26, at: i * 0.2);
  }
  buf.add(hiss(0.3, seed: 37), env: perc(0.02, 0.3), gain: 0.2, at: 0.5);
  return buf.samples;
}

/// The Hunt is out: a low horn swelling, chains shaken and cowbells closing in
/// over a heartbeat.
List<double> rauhnachtChaseStart() {
  final buf = Buffer(2.0);
  for (final (f, g) in [(73.4, 0.14), (110.0, 0.1), (73.9, 0.1)]) {
    buf.add(saw(freq: f, duration: 1.6), env: adsr(0.35, 0.3, 0.8, 0.5, 1.6), gain: g);
  }
  for (final at in [0.0, 0.3, 0.8, 1.1]) {
    buf.add(sweepSine(from: 88, to: 42, duration: 0.2), env: perc(0.004, 0.2), gain: 0.42, at: at);
  }
  buf.add(chains(1.2, seed: 5), gain: 0.5, at: 0.35);
  final rnd = Random(66);
  for (var i = 0; i < 7; i++) {
    buf.add(cowbell(560 + rnd.nextDouble() * 220, 0.35), gain: 0.12 + 0.03 * i, at: 0.45 + i * 0.17 + rnd.nextDouble() * 0.05);
  }
  return buf.samples;
}

/// Shaken off: a glockenspiel falling to rest in D major, and the wind again.
List<double> rauhnachtChaseClear() {
  final buf = Buffer(2.2);
  const notes = [1174.7, 880.0, 740.0, 587.3];
  for (var i = 0; i < notes.length; i++) {
    buf.add(glock(notes[i], 1.2), gain: 0.32, at: i * 0.13);
  }
  buf.add(sine(freq: 146.8, duration: 1.4), env: perc(0.05, 1.4), gain: 0.22, at: 0.5);
  buf.add(hiss(1.0, seed: 41), env: adsr(0.3, 0.2, 0.6, 0.4, 1.0), gain: 0.15, at: 0.9);
  return buf.samples;
}

/// Target met: a church bell, and sleigh bells over a rising major triad.
List<double> rauhnachtGoalReached() {
  final buf = Buffer(2.4);
  buf.add(bell(freq: 146.8, duration: 2.4), gain: 0.3);
  const notes = [587.3, 740.0, 880.0, 1174.7];
  for (var i = 0; i < notes.length; i++) {
    buf.add(glock(notes[i], 1.2), gain: 0.24, at: 0.08 + i * 0.09);
  }
  buf.add(jingle(0.6, seed: 52), gain: 0.25, at: 0.3);
  return buf.samples;
}

/// A music box, wound tight: an up-and-over phrase in D major, slightly out of
/// true the way a cheap comb is. An original figure, no carol.
List<double> rauhnachtUnlock() {
  final buf = Buffer(2.0);
  const notes = [587.3, 740.0, 880.0, 1174.7, 1108.7, 880.0, 1318.5];
  for (var i = 0; i < notes.length; i++) {
    final warp = 1 + 0.004 * sin(i * 1.7);
    final at = i * 0.12 + (i == notes.length - 1 ? 0.08 : 0);
    buf.add(sine(freq: notes[i] * warp, duration: 1.0), env: perc(0.002, 1.0), gain: 0.25, at: at);
    buf.add(sine(freq: notes[i] * warp * 3.98, duration: 0.3), env: perc(0.002, 0.3), gain: 0.06, at: at);
  }
  return buf.samples;
}

/// Delivered: a warm D major chord over a crackling fire, and a bell.
List<double> rauhnachtMissionSuccess() {
  final buf = Buffer(3.0);
  for (final f in [146.8, 220.0, 293.7, 370.0, 440.0]) {
    buf.add(saw(freq: f, duration: 2.6), env: adsr(0.2, 0.3, 0.6, 1.0, 2.6), gain: 0.06);
    buf.add(sine(freq: f, duration: 2.6), env: adsr(0.2, 0.3, 0.7, 1.0, 2.6), gain: 0.12);
  }
  buf.add(crackle(2.8, seed: 9), gain: 0.4);
  buf.add(bell(freq: 587.3, duration: 2.2), gain: 0.2, at: 0.6);
  buf.add(jingle(0.5, seed: 64), gain: 0.15, at: 0.2);
  return buf.samples;
}

/// Sleigh bells: a quick cluster of tiny, high, short-lived bells. [density]
/// thins it out.
List<double> jingle(double duration, {int seed = 0, double density = 1.0}) {
  final buf = Buffer(duration + 0.2);
  final rnd = Random(seed);
  final count = (duration * 40 * density).round();
  for (var i = 0; i < count; i++) {
    final f = 2600 + rnd.nextDouble() * 2200;
    final at = rnd.nextDouble() * duration;
    buf.add(bell(freq: f, duration: 0.12), gain: 0.25 + rnd.nextDouble() * 0.3, at: at);
  }
  return buf.samples;
}

/// A glockenspiel bar: bright, with the bar's high, inharmonic second mode.
List<double> glock(double freq, double duration) {
  final buf = Buffer(duration);
  buf.add(sine(freq: freq, duration: duration), env: perc(0.001, duration), gain: 0.8);
  buf.add(sine(freq: freq * 2.76, duration: duration * 0.3), env: perc(0.001, duration * 0.3), gain: 0.25);
  return buf.samples;
}

/// A cowbell: two clashing square tones, hollow and short.
List<double> cowbell(double freq, double duration) {
  final buf = Buffer(duration);
  buf.add(square(freq: freq, duration: duration, pulseWidth: 0.5), env: perc(0.001, duration), gain: 0.5);
  buf.add(square(freq: freq * 1.48, duration: duration, pulseWidth: 0.5), env: perc(0.001, duration * 0.7), gain: 0.35);
  return buf.samples;
}

/// Chains shaken: bursts of metallic clinks, each a short bright noise ping.
List<double> chains(double duration, {int seed = 0}) {
  final buf = Buffer(duration + 0.1);
  final rnd = Random(seed);
  var t = 0.0;
  while (t < duration) {
    final len = 0.015 + rnd.nextDouble() * 0.03;
    final ping = hiss(len, seed: rnd.nextInt(9999));
    buf.add(ping, env: perc(0.0005, len), gain: 0.4 + rnd.nextDouble() * 0.6, at: t);
    buf.add(sine(freq: 3000 + rnd.nextDouble() * 2500, duration: len), env: perc(0.0005, len), gain: 0.12, at: t);
    // Shaken in fistfuls: clusters with gaps between them.
    t += rnd.nextDouble() < 0.2 ? 0.08 + rnd.nextDouble() * 0.1 : 0.01 + rnd.nextDouble() * 0.025;
  }
  return buf.samples;
}

/// A fire: a soft roar with pops of different sizes scattered through it.
List<double> crackle(double duration, {int seed = 0}) {
  final buf = Buffer(duration);
  buf.add(noise(duration, seed: seed, lowpass: 0.02), env: adsr(0.3, 0.3, 0.8, 0.8, duration), gain: 0.5);
  final rnd = Random(seed + 1);
  var t = 0.05;
  while (t < duration - 0.1) {
    final len = 0.004 + rnd.nextDouble() * 0.012;
    buf.add(noise(len, seed: rnd.nextInt(9999), lowpass: 0.4 + rnd.nextDouble() * 0.5), env: perc(0.0003, len), gain: 0.2 + pow(rnd.nextDouble(), 3) * 0.9, at: t);
    t += 0.02 + pow(rnd.nextDouble(), 2) * 0.18;
  }
  return buf.samples;
}

// ---------------------------------------------------------------------------
// Tiny synthesis kit
// ---------------------------------------------------------------------------

int _n(double seconds) => (seconds * kSampleRate).round();

/// Fixed-length mix bus. [add] lays a voice down at an offset with an envelope.
class Buffer {
  Buffer(double seconds) : samples = List<double>.filled(_n(seconds), 0.0);

  final List<double> samples;

  void add(List<double> voice, {List<double>? env, double gain = 1.0, double at = 0.0}) {
    final offset = _n(at);
    for (var i = 0; i < voice.length; i++) {
      final target = offset + i;
      if (target >= samples.length) break;
      final e = env == null ? 1.0 : (i < env.length ? env[i] : 0.0);
      samples[target] += voice[i] * e * gain;
    }
  }
}

List<double> sine({required double freq, required double duration}) =>
    List<double>.generate(_n(duration), (i) => sin(2 * pi * freq * i / kSampleRate));

List<double> saw({required double freq, required double duration}) => List<double>.generate(_n(duration), (i) {
  final phase = (freq * i / kSampleRate) % 1.0;
  return 2 * phase - 1;
});

List<double> square({required double freq, required double duration, double pulseWidth = 0.5}) =>
    List<double>.generate(_n(duration), (i) {
      final phase = (freq * i / kSampleRate) % 1.0;
      return phase < pulseWidth ? 1.0 : -1.0;
    });

/// Exponential frequency glide, which reads as more musical than a linear one.
double _glide(double from, double to, double p) => from * pow(to / from, p).toDouble();

List<double> sweepSine({required double from, required double to, required double duration}) =>
    _sweep(from, to, duration, (ph) => sin(2 * pi * ph));

List<double> sweepSaw({required double from, required double to, required double duration}) =>
    _sweep(from, to, duration, (ph) => 2 * (ph % 1.0) - 1);

List<double> sweepSquare({required double from, required double to, required double duration}) =>
    _sweep(from, to, duration, (ph) => (ph % 1.0) < 0.5 ? 1.0 : -1.0);

/// Integrates the glide into a continuous phase so sweeps never click.
List<double> _sweep(double from, double to, double duration, double Function(double phase) shape) {
  final n = _n(duration);
  final out = List<double>.filled(n, 0.0);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    phase += _glide(from, to, i / n) / kSampleRate;
    out[i] = shape(phase);
  }
  return out;
}

/// A struck bell: a hum, the strike tone and inharmonic partials above it,
/// each decaying at its own rate — the high ones first.
List<double> bell({required double freq, required double duration}) {
  final n = _n(duration);
  const partials = [(0.5, 0.35, 1.0), (1.0, 1.0, 0.8), (1.19, 0.4, 0.7), (1.56, 0.3, 0.55), (2.0, 0.35, 0.45), (2.74, 0.2, 0.3), (5.4, 0.08, 0.15)];
  return List<double>.generate(n, (i) {
    final t = i / kSampleRate;
    final attack = min(1.0, t / 0.003);
    var v = 0.0;
    for (final (ratio, gain, life) in partials) {
      v += sin(2 * pi * freq * ratio * t) * gain * exp(-t / (duration * life * 0.35));
    }
    return v * attack * 0.4;
  });
}

/// A theremin: a sine gliding between two pitches with a wide, slightly
/// uneven vibrato.
List<double> theremin({
  required double from,
  required double to,
  required double duration,
  double vibrato = 6,
  double depth = 0.02,
}) {
  final n = _n(duration);
  final out = List<double>.filled(n, 0.0);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / kSampleRate;
    final wobble = 1 + depth * sin(2 * pi * vibrato * t + 0.6 * sin(2 * pi * 0.7 * t));
    phase += _glide(from, to, i / n) * wobble / kSampleRate;
    out[i] = sin(2 * pi * phase) + 0.15 * sin(4 * pi * phase);
  }
  return out;
}

/// Noise with its low end taken out — a breath rather than a rumble.
List<double> hiss(double duration, {int seed = 0}) {
  final low = noise(duration, seed: seed, lowpass: 0.08);
  final all = noise(duration, seed: seed, lowpass: 0.5);
  return List<double>.generate(all.length, (i) => all[i] - low[i]);
}

/// White noise run through a one-pole lowpass. [lowpass] 1.0 is unfiltered.
List<double> noise(double duration, {int seed = 0, double lowpass = 1.0}) {
  final rnd = Random(seed);
  final n = _n(duration);
  final out = List<double>.filled(n, 0.0);
  var last = 0.0;
  for (var i = 0; i < n; i++) {
    final white = rnd.nextDouble() * 2 - 1;
    last += (white - last) * lowpass.clamp(0.001, 1.0);
    out[i] = last;
  }
  return out;
}

/// Quantises amplitude to [bits] — the classic "damaged data" texture.
List<double> bitcrush(List<double> input, int bits) {
  final levels = pow(2, bits).toDouble();
  return input.map((s) => (s * levels).roundToDouble() / levels).toList();
}

/// Percussive envelope: fast attack, exponential decay.
List<double> perc(double attack, double duration) {
  final n = _n(duration);
  final a = max(1, _n(attack));
  return List<double>.generate(n, (i) {
    if (i < a) return i / a;
    final p = (i - a) / max(1, n - a);
    return exp(-5.0 * p) * (1 - p);
  });
}

List<double> adsr(double attack, double decay, double sustain, double release, double duration) {
  final n = _n(duration);
  final a = _n(attack);
  final d = _n(decay);
  final r = _n(release);
  return List<double>.generate(n, (i) {
    if (i < a) return a == 0 ? 1.0 : i / a;
    if (i < a + d) return d == 0 ? sustain : 1.0 - (1.0 - sustain) * ((i - a) / d);
    final releaseStart = n - r;
    if (i >= releaseStart && r > 0) return sustain * (1.0 - (i - releaseStart) / r);
    return sustain;
  });
}

/// Scales to [peak] and soft-clips, so nothing ever hits digital full scale.
List<double> normalise(List<double> samples, double peak) {
  var maxAbs = 0.0;
  for (final s in samples) {
    maxAbs = max(maxAbs, s.abs());
  }
  if (maxAbs == 0) return samples;
  final scale = peak / maxAbs;
  return samples.map((s) {
    final v = s * scale;
    return (v - (v * v * v) / 3).clamp(-1.0, 1.0).toDouble();
  }).toList();
}

/// 16-bit mono PCM RIFF/WAVE.
Uint8List encodeWav(List<double> samples) {
  const bitsPerSample = 16;
  const channels = 1;
  final dataBytes = samples.length * 2;
  final out = BytesBuilder();

  void ascii(String s) => out.add(s.codeUnits);
  void u32(int v) => out.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u16(int v) => out.add(Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little));

  ascii('RIFF');
  u32(36 + dataBytes);
  ascii('WAVE');
  ascii('fmt ');
  u32(16);
  u16(1); // PCM
  u16(channels);
  u32(kSampleRate);
  u32(kSampleRate * channels * bitsPerSample ~/ 8); // byte rate
  u16(channels * bitsPerSample ~/ 8); // block align
  u16(bitsPerSample);
  ascii('data');
  u32(dataBytes);

  final pcm = Uint8List(dataBytes);
  final view = pcm.buffer.asByteData();
  for (var i = 0; i < samples.length; i++) {
    view.setInt16(i * 2, (samples[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  out.add(pcm);
  return out.toBytes();
}
