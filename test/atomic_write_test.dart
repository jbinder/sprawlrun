import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/data/atomic_write.dart';
import 'package:sprawl_run/data/profile_repository.dart';
import 'package:sprawl_run/models/profile.dart';

import 'support/fakes.dart';

/// Saves of one document that overlap, as two settings changed in quick
/// succession do.
void main() {
  late Directory root;
  setUp(() => root = tempRoot('atomic'));
  tearDown(() => root.deleteSync(recursive: true));

  test('overlapping writes all land, and the last one asked for stays', () async {
    final file = File('${root.path}/new/document.json');
    // Longest first, so one finishing late would leave its tail or itself.
    await Future.wait([for (var i = 0; i < 30; i++) writeAtomically(file, '$i' * (30000 - i * 1000))]);
    expect(file.readAsStringSync(), '29' * 1000);
    expect(file.parent.listSync(), hasLength(1), reason: 'no .tmp left behind');
  });

  test('a write that fails is reported, and does not hold up the next', () async {
    final file = File('${root.path}/document.json');
    // A directory in the way of the sibling makes the first write fail.
    final blocker = Directory('${file.path}.tmp')..createSync();
    Object? error;
    final first = writeAtomically(file, 'first').catchError((Object e) {
      error = e;
      blocker.deleteSync();
    });
    // Asked for while the first is still under way.
    final second = writeAtomically(file, 'second');
    await Future.wait([first, second]);
    expect(error, isA<FileSystemException>());
    expect(file.readAsStringSync(), 'second');
  });

  test('settings changed in quick succession all save', () async {
    final repo = ProfileRepository(root);
    await Future.wait([
      for (final theme in ['synth', 'volt', 'glacier']) repo.save(Profile(theme: theme)),
    ]);
    expect((await ProfileRepository(root).load()).theme, 'glacier');
  });
}
