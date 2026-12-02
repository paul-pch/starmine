import 'package:flutter_test/flutter_test.dart';
import 'package:starmine/domain/game_data.dart';
import 'package:starmine/domain/story.dart';
import 'package:starmine/ui/notifications.dart';

import '../domain/helpers.dart';

void main() {
  final spec = gameData.story.catalog['solar_storm']!;
  final o = StoryOutcome(key: 'solar_storm', at: t0, kind: StoryOutcomeKind.happened);

  test('malus sans officier : valeur du catalogue, pas de ligne d’officier', () {
    final lines = storyOutcomeLines(gameData, spec, o, state: game(planet()));
    expect(lines.single, startsWith('−25 % d’énergie produite'));
  });

  test('malus atténué : valeur appliquée et officier mentionné', () {
    final s = game(planet()).copyWith(officers: {OfficerKind.engineer: 4});
    final lines = storyOutcomeLines(gameData, spec, o, state: s);
    // −25 % × (1 − 4 × 10 %) = −15 %.
    expect(lines.first, startsWith('−15 % d’énergie produite'));
    expect(lines.last, contains('malus atténué de 40 %'));
  });
}
