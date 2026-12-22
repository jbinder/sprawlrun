import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/mission.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';

/// The colour [line]'s speaker is drawn in: the one their pack gives them
/// (`VoiceProfile.colour`), read from the palette at build time so a theme or
/// a season recolours it.
Color speakerColour(BuildContext context, StoryLine line) => Cy.role(context.read<AppState>().voiceOf(line).colour);
