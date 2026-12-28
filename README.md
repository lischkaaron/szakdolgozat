# Motoros konvojokat támogató, valós idejű navigációs mobilalkalmazás, AI alapú útvonal elemzéssel

Real-time navigation mobile application for motorcycle convoys with AI-based route analysis

## Szakdolgozat Alapadatok

| Megnevezés | Adatok |
| :--- | :---|
| **Szakdolgozó neve** | Lischka Áron |
| **EHA / Neptun kód** | SSPWFB |
| **Szak** | üzemmérnök-informatikus BProf |
| **Tagozat** | nappali |
| **A dolgozat típusa** | Szakdolgozat |
| **Témavezető** | Dr. Jánki Zoltán Richárd |

## Fejlesztői indítás

A projekt két részből áll:

- `lib/` – Flutter mobilalkalmazás (`moto_konvoj`)
- `backend/` – Node.js + Express + PostgreSQL/PostGIS REST API

### 1. Backend

```powershell
cd backend
Copy-Item .env.example .env      # JWT_SECRET átírása ajánlott
docker compose up -d             # PostGIS adatbázis + Adminer
npm install
npm run migrate                  # táblák létrehozása
npm run seed                     # tesztfelhasználók + demó csoport (opcionális)
npm run dev                      # http://localhost:3000
```

Részletek, végpontlista és curl példák: [`backend/README.md`](backend/README.md)

### 2. Flutter alkalmazás

```powershell
flutter pub get

# 1) Mapbox token nélkül (a térkép a tartalék placeholdert mutatja):
flutter run

# 2) Valódi Mapbox térképpel (ajánlott) – a public token a Mapbox fiókodból:
flutter run --dart-define=MAPBOX_ACCESS_TOKEN=pk.eyJ1Ijoi...

# 3) Fizikai telefon USB-n (adb reverse) + Mapbox:
adb reverse tcp:3000 tcp:3000
flutter run --dart-define=API_BASE_URL=http://localhost:3000/api `
  --dart-define=MAPBOX_ACCESS_TOKEN=pk.eyJ1Ijoi...
```

- **Android emulátor:** `http://10.0.2.2:3000/api` (ez az alapértelmezés)
- **Fizikai telefon USB-n (ajánlott):** `adb reverse tcp:3000 tcp:3000`, majd
  a login képernyő alján a **Szerver:** gomb → `http://localhost:3000/api`
  (vagy `--dart-define=API_BASE_URL=http://localhost:3000/api`)
- **Fizikai telefon Wi-Fi-n:** `--dart-define=API_BASE_URL=http://<számítógép-LAN-IP>:3000/api`
- **iOS szimulátor / asztali:** `--dart-define=API_BASE_URL=http://localhost:3000/api`

A szerver címe futásidőben is átállítható (nem kell újrafordítani): a bejelentkező
képernyő alján a **Szerver: …** gombra koppintva megadható a backend címe, ami a
SharedPreferences-be mentődik és azonnal érvénybe lép.

Az alkalmazás indításkor a bejelentkező/regisztráló képernyőt mutatja; a belépés után
jelenik meg a négytagú alsó navigáció (Tervezés / Túráim / Közösség / Profil).

### Közösség: barátok és csoportok

A **Közösség** fül két részre oszlik, és mindkettő a backend valós adataival dolgozik:

- **Barátok:** keresés név vagy e-mail alapján, barátkérés küldése, bejövő kérések
  elfogadása/elutasítása, saját kérés visszavonása, barát eltávolítása.
- **Csoportok:** csoport létrehozása, átnevezése és leírásának szerkesztése, törlése,
  tagok hozzáadása (csak barátból) és eltávolítása, illetve kilépés a csoportból.

A listák lehúzással frissíthetők, a módosítások azonnal a PostgreSQL adatbázisba
kerülnek (`/api/friends`, `/api/groups` végpontok). A csoport tulajdonosa az, aki
létrehozta; ő szerkesztheti és törölheti a csoportot, valamint tagokat kezelhet.

### Túratervezés: mentés, indítás és meghívás

A **Tervezés** fülön kiválasztott útvonalhoz a „RÉSZTVEVŐK MEGHÍVÁSA” kártyán a
backendről betöltött barátok és csoportok közül lehet választani (a kiválasztott
elemek sárgán jelennek meg). A **TÚRA MENTÉSE** `draft`, a **TÚRA INDÍTÁSA**
`active` státusszal menti a túrát a `POST /api/tours` végponton, a kiválasztott
barátokat (`inviteUserIds`) és csoportokat (`inviteGroupIds`) pedig meghívja.
A meghívottak `invited` állapotba kerülnek, és a
`PATCH /api/tours/:id/members/me` végponton fogadhatják el vagy utasíthatják el
a meghívást; a vezető a `PATCH /api/tours/:id` végponttal léptetheti a túra
státuszát (`draft` → `planned` → `active` → `finished`; a lépések átugorhatók,
például egy mentett tervezetből egyből `active` is lehet).

### Túráim: mentett túrák és meghívások

A **Túráim** fül a `GET /api/tours` végpont adatait mutatja, két szekcióban:

- **Beérkező meghívások:** ahol a bejelentkezett felhasználó `invited` (vagy
  korábban `declined`) állapotban van. Itt látszik a meghívó neve, az útvonal és
  a résztvevők száma; az **ELFOGADÁS** / **ELUTASÍTÁS** gombok a
  `PATCH /api/tours/:id/members/me` végpontot hívják. Elfogadás után a túra
  átkerül a saját túrák közé; elutasítva a kártya „Elutasítva” jelöléssel marad,
  és később még elfogadható.
- **Saját túráim:** a vezetőként vagy elfogadott résztvevőként látott túrák
  státuszcímkével (Tervezet / Ütemezve / Aktív / Befejezett), szereppel
  (Vezető / Résztvevő), résztvevő- és meghívás-számmal.
  - a vezető a mentett (vagy ütemezett) túrát az **INDÍTÁS** gombbal indítja
    (`PATCH /api/tours/:id` → `active`), az aktívat **MEGNYITÁS**-sal nyitja meg,
    a **TÖRLÉS** gombbal (megerősítés után) törli a túrát;
  - a résztvevő az aktív túrát nyithatja meg, illetve a **KILÉPÉS** gombbal
    lemondhatja a részvételét (`DELETE /api/tours/:id/members/:userId`).

A túra képernyő a megnyitott túra valós adatait mutatja: az útvonalat, a
résztvevők számát és a vezetőt. A felső X gombbal a vezető befejezi a túrát
(`PATCH /api/tours/:id` → `finished`), a résztvevő pedig kilép a túra nézetből
(a túra a vezetőnél tovább fut). A lista lehúzással frissíthető.

### Valódi térkép: Mapbox

A térkép a **Mapbox** stílus-csempéit használja (`flutter_map` + Mapbox
`outdoors-v12` stílus, `tiles/256/{z}/{x}/{y}@2x` azaz 512 px-es retina
csempék), a helykeresés a **Mapbox Geocoding API**, az útvonal pedig a **Mapbox
Directions API** (vezetési profil) eredménye.

**Token beszerzése (ingyenes):**

1. Regisztráció: <https://account.mapbox.com/auth/signup/>
2. Belépés után: <https://account.mapbox.com/access-tokens/> – a lista tetején a
   **Default public token** (`pk.eyJ1Ijoi...`). Ez minden „public” jogosultságot
   tartalmaz (csempék, geocoding, directions), nekünk ez elég.
3. A tokent fordítási paraméterként adjuk át
   (`--dart-define=MAPBOX_ACCESS_TOKEN=...`), így nem kerül a verziókezelőbe.
   Ha nincs megadva, a térkép a tartalék (placeholder) nézetet mutatja, és a
   tervező a beépített népszerű úti célok listáját használja.

**Mit tud a térkép:**

- **Tervezés fül, 0. lépés:** a keresősáv a Mapbox Geocoding találatait listázza
  (magyar nyelvű, Magyarországra szűrt találatok, 350 ms késleltetéssel); a
  kiválasztott úti célra a térkép rárepül. A térkép a **saját (jelenlegi)
  helyzetet** is mutatja (nyíl jelölő), a jobb alsó **„Saját helyzetre”** gomb
  pedig rárepül a jelenlegi pozícióra (nagyítás: 15). A **Jelenlegi
  tartózkodási hely** induláshoz a `geolocator` csomag kéri le a GPS-pozíciót
  (Android/iOS engedélykéréssel), de beírható más indulási hely is (ezt is
  geocoding oldja fel). A térkép kézzel is mozgatható és forgatható
  (két ujjas mozdulat).
- **Tervezés fül, 1–2. lépés:** a **Mapbox Directions** által számolt valódi
  útvonal jelenik meg a térképen, távolsággal és menetidővel; ezek a túra
  mentésekor a backendre is bekerülnek (`originLat`, `originLng`,
  `destinationLat`, `destinationLng`, `distanceM`, `durationS`).
- **Túra képernyő:** lásd a következő szakaszt (navigációs nézet).
- A térkép jobb alsó sarkában a Mapbox által előírt **© Mapbox © OpenStreetMap**
  hivatkozás szerepel (a túra képernyőn az alsó blokk fölött).

**Engedélyek:** Android `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`
(`android/app/src/main/AndroidManifest.xml`), iOS
`NSLocationWhenInUseUsageDescription` (`ios/Runner/Info.plist`).

### Aktív túra képernyő: Google Maps stílusú navigáció

A túra megnyitásakor (illetve indításakor) a túra képernyő navigációs nézetben
jelenik meg:

- **Valódi térkép, valódi útvonallal:** a túra mentett koordinátáiból a Mapbox
  Directions (vezetési profil, `steps=true`) adja a vonalat és a manővereket.
  A korábbi, koordináta nélkül mentett túrák továbbra is a placeholder térképen
  látszanak.
- **Élő helyzet (GPS + iránytű, Google Maps módra):** a `geolocator`
  pozíció-streamje (`distanceFilter: 3 m`) valós időben frissíti a saját
  pozíciót, a `flutter_compass` pedig a **telefon irányát** adja (az Android
  `-180..180` fokos értékét a `HeadingService` normalizálja 0..360 közé). A
  térkép **a telefon irányába fordul** (a képernyő teteje mindig „előre” van),
  a saját pozíció **nyila középen, mindig előre mutat**, a kamera pedig követi a
  pozíciót (nagyítás: 16). Ha nincs iránytű, a GPS haladási iránya marad a
  forgatás alapja. **Kézi mozgatás/forgatás** után a térkép „szabad nézetben”
  marad (nem ugrik vissza), a gyorsgombok fölötti jobb alsó **„Saját helyzetre”**
  gombbal lehet visszaállítani a középre igazított, a telefon irányába fordított
  nézetet. A résztvevők monogramjai a valódi pozíciójukon jelennek meg (lásd a
  következő szakaszt).
- **Felső sáv – következő manőver:** a pozíciót az útvonalra vetítve
  (`lib/utils/route_progress.dart`) számoljuk, melyik a következő manőver, és
  mennyi van még hozzá: pl. `35 m`, `Fordulj jobbra`, `Lenkey utca` ikonnal
  (balra/jobbra/egyenes/visszafordulás/érkezés). Amíg nincs útvonal vagy GPS,
  a sáv a honnan–hová összegzést mutatja.
- **Alsó blokk (egyben):** felül a **mindig látható gyorsgombok** (LASSÍTÁS,
  GYORSÍTÁS, PIHENŐ, SOS) – nem kell kinyitni őket; alatta az **ÉRKEZÉS**
  (várható érkezési idő, pl. `15:53`), a hátralévő táv és menetidő, valamint a
  vezető és a résztvevők száma. A jobb szélen az **X** gombbal a vezető befejezi
  a túrát (`finished`), a résztvevő pedig kilép a nézetből.

### Tagok valós idejű helyzete (Socket.io)

A túra képernyő nyitva tartása alatt minden résztvevő megosztja a saját
pozícióját, és a többiekét valós időben látja a térképen:

- **Küldés:** a GPS-stream minden új pozícióját a kliens a
  `POST /api/tours/:id/positions` végpontra küldi, de legfeljebb 5 másodpercenként
  és csak 10 méter megtétele után (`lib/services/positions_service.dart`).
- **Fogadás:** a backend a `positions` táblába ment (PostGIS `geom` trigerrel),
  majd Socket.io-n azonnal kiküldi a túra szobájába (`position:update`). A kliens
  (socket_io_client) a JWT tokennel kapcsolódik, `tour:join`-nal lép be a
  szobába, és előbb a `GET /api/tours/:id/positions` végpontról betölti a
  legutóbbi ismert pozíciókat (`lib/services/tour_realtime.dart`).
- **Megjelenítés:** a tagok monogramjai a **valódi pozíciójukon** jelennek meg
  (a saját pozíció külön, nyílként). Amíg egy tagról még nincs pozíció, a
  jelölője a kiindulópont körül marad.

A Socket.io ugyanazon a porton fut, mint a REST API (`ws://<szerver>:3000`), a
részletek a `backend/README.md` „Valós idejű csatorna” szakaszában vannak.

### Kész tesztfelhasználók (fejlesztői adatbázis)

| E-mail | Jelszó | Megjegyzés |
| :--- | :--- | :--- |
| `alice@example.com` | `titkosJelszo123` | Yamaha MT-07, barátja Bob |
| `bob@example.com` | `titkosJelszo123` | Honda CB500X, barátja Alice |

Új fiók a regisztrációs képernyőn is létrehozható. Ha a fiókok nem léteznek
(pl. üres adatbázis), a `cd backend; npm run seed` paranccsal hozhatók létre
(a szkript a barátságot és egy demó csoportot is beállít).

### Tesztek

```powershell
flutter analyze
flutter test

# Élő backend elleni füstteszt (a backend fusson közben):
dart run tool/api_smoke_test.dart
```

