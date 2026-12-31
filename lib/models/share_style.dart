import '../l10n/l10n.dart';

/// How a shared image is laid out. The names are stored in the profile.
enum ShareStyle {
  terminal,
  poster,
  caseFile;

  static ShareStyle parse(Object? name) =>
      values.firstWhere((style) => style.name == name, orElse: () => ShareStyle.terminal);

  String get label => switch (this) {
    ShareStyle.terminal => l10n.shareStyleTerminal,
    ShareStyle.poster => l10n.shareStylePoster,
    ShareStyle.caseFile => l10n.shareStyleCaseFile,
  };
}
