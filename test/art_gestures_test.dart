import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/features/player/art_gestures.dart';

void main() {
  test('the art splits into left, middle and right thirds', () {
    expect(artZoneAt(10, 300), ArtZone.back);
    expect(artZoneAt(150, 300), ArtZone.favorite);
    expect(artZoneAt(290, 300), ArtZone.forward);
  });

  test('jumps move 10 seconds and stay inside the song', () {
    const total = Duration(minutes: 3);
    expect(nudge(const Duration(seconds: 50), total, ArtZone.back),
        const Duration(seconds: 40));
    expect(nudge(const Duration(seconds: 4), total, ArtZone.back), Duration.zero);
    expect(nudge(const Duration(seconds: 50), total, ArtZone.forward),
        const Duration(seconds: 60));
    expect(nudge(const Duration(seconds: 175), total, ArtZone.forward), total);
  });
}
