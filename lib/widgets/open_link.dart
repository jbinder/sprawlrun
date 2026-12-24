import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/project_links.dart';
import '../theme/cyber_palette.dart';
import '../theme/cyber_theme.dart';

/// Hands [url] to the browser through [open], and says so on screen, with the
/// address to copy, when nothing took it: [shown] where [url] itself is too
/// long to read.
Future<void> openLinkOrSay(
  BuildContext context,
  Uri url, {
  Future<bool> Function(Uri url) open = openInBrowser,
  Uri? shown,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await open(url)) return;
  messenger.showSnackBar(
    SnackBar(content: Text(l10n.contributeNoBrowser('${shown ?? url}'), style: CyType.body(size: 14, color: Cy.red))),
  );
}
