/// What a double-tap on the Now Playing art does, by where it lands.
enum ArtZone { back, favorite, forward }

ArtZone artZoneAt(double x, double width) {
  if (x < width / 3) return ArtZone.back;
  if (x > width * 2 / 3) return ArtZone.forward;
  return ArtZone.favorite;
}

const artJump = Duration(seconds: 10);

/// The position after a 10 s jump, kept between 0 and [total].
Duration nudge(Duration pos, Duration total, ArtZone zone) {
  final target = switch (zone) {
    ArtZone.back => pos - artJump,
    ArtZone.forward => pos + artJump,
    ArtZone.favorite => pos,
  };
  if (target < Duration.zero) return Duration.zero;
  if (total > Duration.zero && target > total) return total;
  return target;
}

/// Swipe down to close: a long drag, or a medium one that's still moving.
bool shouldCloseOnSwipe({required double distance, required double velocity}) =>
    distance >= 120 || (distance >= 60 && velocity >= 500);
