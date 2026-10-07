import 'package:flutter_test/flutter_test.dart';
import 'package:videobooth/domain/models.dart';

void main() {
  test(
    'boomerang doubles edited duration and preserves source and effects',
    () {
      final original = RenderRecipe.preset(0);
      final changed = original.withChanges({
        'boomerang': true,
        'filter': 'warm',
        'filterStrength': .4,
      });
      final restored = RenderRecipe.fromJson(changed.toJson());
      expect(restored.sourceMs, original.sourceMs);
      expect(restored.outputUs, original.outputUs * 2);
      expect(restored.filter, 'warm');
      expect(restored.filterStrength, .4);
      expect(restored.validate(), isNull);
      final legacy = original.toJson()
        ..remove('boomerang')
        ..remove('filter')
        ..remove('filterStrength');
      expect(RenderRecipe.fromJson(legacy).boomerang, isFalse);
      expect(RenderRecipe.fromJson(legacy).filter, 'original');
      expect(changed.withChanges({'filter': 'invalid'}).validate(), isNotNull);
      expect(
        changed.withChanges({'filterStrength': double.nan}).validate(),
        isNotNull,
      );
      expect(
        RenderRecipe(
          segments: const [SpeedSegment(sourceMs: 30000, speed: .25)],
          boomerang: true,
        ).validate(),
        isNotNull,
      );
    },
  );
  test(
    'three requested speed patterns calculate source and rendered duration',
    () {
      final expected = [(7000, 8000), (6000, 9000), (10000, 14000)];
      for (var i = 0; i < 3; i++) {
        final recipe = RenderRecipe.preset(i);
        expect(recipe.sourceMs, expected[i].$1);
        expect(recipe.outputMs, expected[i].$2);
        expect(recipe.validate(), isNull);
      }
    },
  );

  test('slow motion determines minimum capture fps and does not stretch music settings', () {
    final recipe = RenderRecipe(
      segments: const [
        SpeedSegment(sourceMs: 1500, speed: .25),
        SpeedSegment(sourceMs: 3000, speed: 2),
      ],
      musicStartMs: 17000,
    );
    expect(recipe.outputUs, 7500000);
    expect(recipe.minimumCaptureFps(), 120);
    expect(RenderRecipe.fromJson(recipe.toJson()).musicStartMs, 17000);
  });

  test('invalid or excessively long segments fail validation', () {
    for (final speed in [0.0, double.nan, double.infinity, -1.0, 8.0]) {
      expect(
        RenderRecipe(segments: [SpeedSegment(sourceMs: 1000, speed: speed)])
            .validate(),
        isNotNull,
      );
    }
    expect(
      RenderRecipe(segments: const [SpeedSegment(sourceMs: 100, speed: 2)])
          .validate(),
      isNotNull,
    );
    expect(
      RenderRecipe(
        segments: List.filled(4, const SpeedSegment(sourceMs: 30000, speed: 2)),
      ).validate(),
      isNotNull,
    );
    expect(
      RenderRecipe(
        segments: List.filled(
          2,
          const SpeedSegment(sourceMs: 30000, speed: .25),
        ),
      ).validate(),
      isNotNull,
    );
  });

  test('capture recipe remains unchanged when event preset changes', () {
    final original = RenderRecipe.preset(0);
    final snapshot = RenderRecipe.fromJson(original.toJson());
    final changed = original.withChanges({
      'segments': const [SpeedSegment(sourceMs: 5000, speed: 2)]
          .map((s) => s.toJson())
          .toList(),
    });
    expect(snapshot.outputMs, 8000);
    expect(changed.outputMs, 2500);
    expect(
      () => snapshot.segments.add(const SpeedSegment(sourceMs: 1000, speed: 1)),
      throwsUnsupportedError,
    );
  });

  test('resolution is saved in the recipe snapshot and invalid pairs fail', () {
    final hd = RenderRecipe.preset(0)
        .withChanges({'width': 720, 'height': 1280});
    expect(hd.validate(), isNull);
    expect(hd.resolutionLabel, '720p');
    expect(RenderRecipe.fromJson(hd.toJson()).height, 1280);
    expect(RenderRecipe.preset(0).resolutionLabel, '1080p');
    final uhd = hd.withChanges({'width': 2160, 'height': 3840});
    expect(uhd.validate(), isNull);
    expect(uhd.resolutionLabel, '4K');
    expect(hd.withChanges({'height': 1920}).validate(), isNotNull);
  });
}
