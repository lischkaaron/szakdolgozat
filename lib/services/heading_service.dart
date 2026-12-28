import 'package:flutter_compass/flutter_compass.dart';

/// A telefon iránytűje (mágneses észak felé mért irányszög).
///
/// A navigációs nézetben ezzel forog a térkép: mindig a telefon által mutatott
/// irány legyen a képernyő teteje, a saját pozíció nyila pedig előre mutasson
/// – mint a Google Maps navigációjában.
class HeadingService {
  /// A telefon irányának folyama fokban (0..360, 0 = észak, 90 = kelet).
  ///
  /// Az Android `SensorManager.getOrientation` **-180..180** fokot ad (nyugat
  /// felé negatív!), ezért itt minden értéket 0..360 közé normalizálunk – enélkül
  /// a nyugati irányok kimaradnának, és a térkép forgatása „megakadna”.
  /// Ha az eszközön nincs iránytű, a folyam üres marad (ilyenkor a GPS haladási
  /// iránya marad a forgatás alapja).
  Stream<double> get headings {
    final Stream<CompassEvent>? events = FlutterCompass.events;

    if (events == null) {
      return const Stream<double>.empty();
    }

    return events
        .map((CompassEvent event) => event.heading)
        .where((double? heading) => heading != null && heading.isFinite)
        .map((double? heading) => normalize(heading!));
  }

  /// Szög normalizálása 0..360 fok közé (a negatív értékeket is kezeli).
  static double normalize(double degrees) {
    final double value = degrees % 360;
    return value < 0 ? value + 360 : value;
  }
}
