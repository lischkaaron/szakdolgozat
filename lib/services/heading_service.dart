import 'package:flutter_compass/flutter_compass.dart';

/// A telefon iránytűje (mágneses észak felé mért irányszög).
///
/// A navigációs nézetben ezzel forog a térkép: mindig a telefon által mutatott
/// irány legyen a képernyő teteje, a saját pozíció nyila pedig előre mutasson
/// – mint a Google Maps navigációjában.
class HeadingService {
  /// A telefon irányának folyama fokban (0 = észak, 90 = kelet).
  ///
  /// Csak érvényes (0..360 közötti) értékeket ad; ha az eszközön nincs iránytű,
  /// a folyam üres marad (ilyenkor a GPS haladási iránya marad a forgatás alapja).
  Stream<double> get headings {
    final Stream<CompassEvent>? events = FlutterCompass.events;

    if (events == null) {
      return const Stream<double>.empty();
    }

    return events
        .map((CompassEvent event) => event.heading)
        .where(
          (double? heading) =>
              heading != null && heading >= 0 && heading <= 360,
        )
        .cast<double>();
  }
}
