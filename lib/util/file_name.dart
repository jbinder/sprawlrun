String _two(int v) => v.toString().padLeft(2, '0');

/// `2026-09-23-0641`, for the name of an exported file: sorts chronologically
/// and survives a share sheet on every Android version. With [seconds], for
/// files that can be written twice within a minute.
String fileStamp(DateTime at, {bool seconds = false}) =>
    '${at.year}-${_two(at.month)}-${_two(at.day)}-${_two(at.hour)}${_two(at.minute)}${seconds ? _two(at.second) : ''}';

/// [text] in lower-case letters, digits and single hyphens; empty if nothing
/// of it is left.
String fileSlug(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
