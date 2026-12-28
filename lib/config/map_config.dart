/// A Mapbox térkép és a helyhez kötött szolgáltatások (Geocoding, Directions)
/// beállításai.
///
/// A hozzáférési tokent fordítási időben kell megadni, így nem kerül a
/// verziókezelőbe:
///
///   flutter run --dart-define=MAPBOX_ACCESS_TOKEN=pk.eyJ1Ijoi...
///
/// A `pk.` (public) token elég mindenhez, amit használunk: stílus-csempék,
/// helykeresés és útvonaltervezés. Token nélkül az alkalmazás a tartalék
/// (placeholder) térképet mutatja, így a tesztek hálózat nélkül futnak.
class MapConfig {
  const MapConfig._();

  /// Mapbox public access token (`pk.…`) a fordítási paraméterekből.
  static const String accessToken = String.fromEnvironment(
    'MAPBOX_ACCESS_TOKEN',
  );

  /// Van-e használható Mapbox token.
  static bool get isConfigured => accessToken.trim().isNotEmpty;

  /// A használt Mapbox stílus azonosítója.
  ///
  /// `outdoors-v12`: domborzat, természet, utak – motoros túrákhoz ez a
  /// legolvashatóbb.
  static const String styleId = 'mapbox/outdoors-v12';

  /// A Mapbox REST API gyökere (Geocoding, Directions).
  static const String apiBase = 'https://api.mapbox.com';

  /// Stílus-csempe URL-sablon a `flutter_map` TileLayeréhez.
  ///
  /// A Mapbox `tiles/256/...@2x` végpontja 512 px-es (retina) képet ad a
  /// hagyományos 256-os csempe-rácson, ezért a `TileLayer` alapértelmezett
  /// `tileDimension: 256` beállításával kell használni (nem kell sem
  /// `tileDimension: 512`, sem `zoomOffset`).
  static String get tileUrlTemplate =>
      'https://api.mapbox.com/styles/v1/$styleId/tiles/256/{z}/{x}/{y}@2x'
      '?access_token=$accessToken';

  /// Alapértelmezett térképnézet, ha még nincs útvonal (Magyarország).
  static const double defaultLat = 47.2;
  static const double defaultLng = 19.3;
  static const double defaultZoom = 7;

  /// Nagyítás, amikor egyetlen (kiválasztott) helyre ülünk rá.
  static const double placeZoom = 11;
}
