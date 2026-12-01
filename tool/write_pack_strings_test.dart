import 'package:flutter_test/flutter_test.dart';

import 'pack_strings.dart' as pack_strings;

/// Runs `pack_strings.dart` — a tool, not a test, and outside `test/` so
/// `flutter test` never writes files as a side effect.
///
///     fvm flutter test tool/write_pack_strings_test.dart
///     fvm flutter test --dart-define=PACK=my_pack.json tool/write_pack_strings_test.dart
///
/// `dart run` cannot load it: a pack's colours are Flutter's `Color`, so
/// reading a pack needs Flutter, and the test runner has it.
void main() {
  test('pack strings', () {
    const pack = String.fromEnvironment('PACK');
    pack_strings.main([if (pack.isNotEmpty) pack]);
  });
}
