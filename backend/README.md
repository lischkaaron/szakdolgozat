# Motoros Konvoj – Backend

Node.js + Express + PostgreSQL/PostGIS REST API a szakdolgozat mobilalkalmazásához.
Ez a backend az **M1–M2 mérföldkő** alapja: adatbázis séma, regisztráció/bejelentkezés
(JWT), profil- és barátkezelés, motoros csoportok, valamint túrák mentése,
meghívása és státuszkezelése.

## Követelmények

- Node.js 20 vagy újabb (a fejlesztés Node 24-gyel történt)
- Docker Desktop (WSL2 backend) a PostGIS adatbázishoz

## Indítás (fejlesztői környezet)

```powershell
cd backend

# 1) Környezeti változók
Copy-Item .env.example .env
#   -> nyisd meg a .env fájlt és írd át a JWT_SECRET értékét

# 2) Adatbázis indítása (PostGIS + Adminer)
docker compose up -d

# 3) Függőségek
npm install

# 4) Táblák létrehozása
npm run migrate

# 5) Mintaadatok (alice@example.com / bob@example.com, barátság + demó csoport)
npm run seed

# 6) Szerver indítása (fejlesztői, automatikus újratöltéssel)
npm run dev
```

Ellenőrzés: <http://localhost:3000/health> → `{"status":"ok","db":"up", ...}`

- API dokumentáció (Swagger UI): <http://localhost:3000/api/docs>
- OpenAPI leírás: <http://localhost:3000/openapi.yaml>
- Adminer (adatbázis böngésző): <http://localhost:8081>
  – Rendszer: PostgreSQL, Szerver: `db`, Felhasználó: `moto`, Jelszó: `moto_dev_pw`, Adatbázis: `moto_konvoj`

Leállítás: `Ctrl+C` a szervernél, majd `docker compose down` (az adatok megmaradnak a
`moto_pgdata` volume-ban; teljes törléshez `docker compose down -v`).

A `npm run seed` bármikor újrafuttatható: nem hoz létre duplikátumokat, a meglévő
tesztfelhasználók jelszavát/adatait visszaállítja, és biztosítja az Alice–Bob
barátságot, valamint a „Betyár Riders Klub” demó csoportot (Alice tulajdonos,
Bob tag).

## Kitelepítés (Docker / felhő)

- **Docker image:** `docker build -t moto-konvoj-api .` – a `Dockerfile`
  (Node 20 alpine, csak a production függőségek) a `src/`, `migrations/` és
  `openapi.yaml` fájlokat tartalmazza; `USER node`-ként fut. Az
  `docker-entrypoint.sh` indulás előtt lefuttatja a migrációkat
  (`RUN_MIGRATIONS=false` esetén kihagyja), majd elindítja az API-t.
- **Egy VPS-en minden (PostGIS + API + HTTPS):**
  `docker compose -f docker-compose.prod.yml --env-file .env.prod up -d --build`
  (a `.env.prod`-t a `.env.prod.example` alapján kell kitölteni; a Caddy a
  `DOMAIN`-re automatikusan kér tanúsítványt).
- **Felhős szolgáltatók (Render, Fly.io) + felhős Postgres (Neon/Supabase):**
  a `DATABASE_URL`-ben `?sslmode=require` kell – a `src/db/pool.js` ekkor SSL-en
  kapcsolódik. A gyökérben lévő `render.yaml` blueprinttel a Renderen egy
  kattintással kitelepíthető; a részletes lépések a gyökér `README.md`
  „Kitelepítés” című szakaszában vannak.

## Végpontok

| Metódus | Útvonal | Auth | Leírás |
| --- | --- | --- | --- |
| GET | `/health` | – | API + adatbázis állapot |
| POST | `/api/auth/register` | – | Regisztráció → `{ token, user }` |
| POST | `/api/auth/login` | – | Bejelentkezés → `{ token, user }` |
| GET | `/api/users/me` | Bearer | Saját profil |
| PATCH | `/api/users/me` | Bearer | Profil módosítása (`displayName`, `motorcycle`) |
| GET | `/api/users/search?q=` | Bearer | Felhasználó keresése (barátkéréshez) |
| GET | `/api/friends` | Bearer | Barátlista |
| GET | `/api/friends/requests` | Bearer | Függő (`pending`) és lezárt (`history`) kérések |
| POST | `/api/friends/requests` | Bearer | Barátkérés küldése (`{email}` vagy `{userId}`) |
| POST | `/api/friends/requests/:id/accept` | Bearer | Kérés elfogadása (csak a címzett) |
| POST | `/api/friends/requests/:id/decline` | Bearer | Kérés elutasítása |
| DELETE | `/api/friends/requests/:id` | Bearer | Saját függő barátkérés visszavonása |
| DELETE | `/api/friends/:userId` | Bearer | Barátság megszüntetése |
| GET | `/api/groups` | Bearer | Saját csoportok (tagokkal) |
| POST | `/api/groups` | Bearer | Új csoport (`{name, description?}`) |
| GET | `/api/groups/:id` | Bearer | Csoport részletei (csak tag) |
| PATCH | `/api/groups/:id` | Bearer | Név/leírás módosítása (csak tulajdonos) |
| DELETE | `/api/groups/:id` | Bearer | Csoport törlése (csak tulajdonos) |
| POST | `/api/groups/:id/members` | Bearer | Tag hozzáadása barátból (csak tulajdonos) |
| DELETE | `/api/groups/:id/members/:userId` | Bearer | Tag eltávolítása / kilépés |
| GET | `/api/tours` | Bearer | Saját túrák (vezetőként vagy meghívottként) |
| POST | `/api/tours` | Bearer | Új túra, opcionális meghívással (`inviteUserIds`, `inviteGroupIds`) |
| GET | `/api/tours/:id` | Bearer | Túra részletei (csak résztvevő) |
| PATCH | `/api/tours/:id` | Bearer | Cím / státusz módosítása (csak vezető; a státusz csak előre léphet) |
| DELETE | `/api/tours/:id` | Bearer | Túra törlése (csak vezető) |
| POST | `/api/tours/:id/members` | Bearer | Résztvevő meghívása barátból vagy csoportból (csak vezető) |
| PATCH | `/api/tours/:id/members/me` | Bearer | Meghívás elfogadása / elutasítása |
| DELETE | `/api/tours/:id/members/:userId` | Bearer | Résztvevő eltávolítása / részvétel lemondása |
| GET | `/api/tours/:id/positions` | Bearer | A résztvevők legutóbbi ismert pozíciói (csak tag) |
| POST | `/api/tours/:id/positions` | Bearer | Saját pozíció rögzítése (`{lat, lng, speedMps?, heading?}`) |

Hibák egységes formátumban: `{ "error": { "message": "..." } }`.

A túra státusza csak előre léphet (`draft` → `planned` → `active` → `finished`),
de a lépések átugorhatók: egy mentett tervezet (`draft`) egyetlen kéréssel
elindítható (`active`). Visszafelé léptetni nem lehet (HTTP 400).

## Valós idejű csatorna (Socket.io)

A Socket.io ugyanazon a porton fut, mint a REST API (`ws://localhost:3000`).

- **Hitelesítés:** a kézfogásban küldött JWT tokennel
  (`auth: { token: '<Bearer token>' }`); érvénytelen vagy hiányzó token esetén a
  kapcsolat elutasítva.
- **`tour:join`** – `{ tourId }`: belépés a túra szobájába. Csak elfogadott
  résztvevő léphet be; a válasz ack: `{ ok: true }` vagy `{ ok: false, error }`.
- **`tour:leave`** – `{ tourId }`: kilépés a szobából.
- **`position:update`** (szerver → kliens): `{ tourId, position }`, ahol a
  `position` ugyanolyan alakú, mint a `GET /api/tours/:id/positions` elemei
  (`userId`, `displayName`, `lat`, `lng`, `speedMps`, `heading`, `recordedAt`).

A `POST /api/tours/:id/positions` kérés rögzíti a pozíciót a `positions`
táblába (a PostGIS `geom` mezőt trigger tölti), majd azonnal kiküldi a
`position:update` eseményt a túra szobájában lévő összes kliensnek – így a
többi résztvevő térképén valós időben mozognak a jelölők. A szoba üzeneteit
mindenki megkapja, a saját pozícióját a kliens azonosító alapján szűri.

## Kézi tesztelés (PowerShell)

> PowerShellben a `curl` a `Invoke-WebRequest` aliasa, ezért használj `curl.exe`-t,
> vagy az alábbi `Invoke-RestMethod` példákat.

```powershell
$base = 'http://localhost:3000'

# 1) Regisztráció
$alice = Invoke-RestMethod -Method Post -Uri "$base/api/auth/register" -ContentType 'application/json' `
  -Body '{"email":"alice@example.com","password":"titkosJelszo123","displayName":"Alice","motorcycle":"Yamaha MT-07"}'

$bob = Invoke-RestMethod -Method Post -Uri "$base/api/auth/register" -ContentType 'application/json' `
  -Body '{"email":"bob@example.com","password":"titkosJelszo123","displayName":"Bob"}'

# 2) Saját profil
$headers = @{ Authorization = "Bearer $($alice.token)" }
Invoke-RestMethod -Uri "$base/api/users/me" -Headers $headers

# 3) Barátkérés küldése Bobnak
Invoke-RestMethod -Method Post -Uri "$base/api/friends/requests" -Headers $headers `
  -ContentType 'application/json' -Body '{"email":"bob@example.com"}'

# 4) Bob elfogadja
$bobHeaders = @{ Authorization = "Bearer $($bob.token)" }
$pending = Invoke-RestMethod -Uri "$base/api/friends/requests" -Headers $bobHeaders
$requestId = $pending.pending[0].id
Invoke-RestMethod -Method Post -Uri "$base/api/friends/requests/$requestId/accept" -Headers $bobHeaders

# 5) Barátlisták
Invoke-RestMethod -Uri "$base/api/friends" -Headers $headers
Invoke-RestMethod -Uri "$base/api/friends" -Headers $bobHeaders

# 6) Csoport létrehozása, majd Bob hozzáadása (csak barátot lehet)
$group = Invoke-RestMethod -Method Post -Uri "$base/api/groups" -Headers $headers `
  -ContentType 'application/json' -Body (@{ name = 'Betyár Riders Klub'; description = 'Hétvégi túrák' } | ConvertTo-Json)

Invoke-RestMethod -Method Post -Uri "$base/api/groups/$($group.group.id)/members" -Headers $headers `
  -ContentType 'application/json' -Body (@{ userId = $bob.user.id } | ConvertTo-Json)

# 7) Bob csoportjai (tagként látja)
Invoke-RestMethod -Uri "$base/api/groups" -Headers $bobHeaders

# 8) Túra létrehozása Bob meghívásával, majd Bob elfogadja
$tour = Invoke-RestMethod -Method Post -Uri "$base/api/tours" -Headers $headers `
  -ContentType 'application/json' -Body (@{
    title = 'Budapest ➔ Eger'
    originName = 'Budapest'
    destinationName = 'Eger'
    status = 'planned'
    inviteUserIds = @($bob.user.id)
  } | ConvertTo-Json)

Invoke-RestMethod -Method Patch -Uri "$base/api/tours/$($tour.tour.id)/members/me" `
  -Headers $bobHeaders -ContentType 'application/json' -Body '{"status":"accepted"}'
```

Bash/macOS alatt ugyanez `curl`-lal:

```bash
curl -X POST http://localhost:3000/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{"email":"alice@example.com","password":"titkosJelszo123","displayName":"Alice"}'
```

## Projekt felépítés

```
backend/
  docker-compose.yml      PostGIS + Adminer
  migrations/001_init.sql  teljes kezdő séma
  migrations/002_group_updated_at.sql  csoportok updated_at + tag index
  openapi.yaml            API leírás (Swagger UI-hoz)
  src/
    index.js              belépési pont, graceful shutdown
    app.js                Express app (helmet, cors, json, hibakezelés)
    config.js             .env betöltés + alapértelmezések
    db/pool.js            pg kapcsolatpool
    db/migrate.js         SQL migráció futtató
    db/seed.js            fejlesztői mintaadatok (tesztfelhasználók, barátság, csoport)
    middleware/auth.js    JWT kiállítás és Bearer ellenőrzés
    middleware/error.js   404 + egységes hibaválasz
    routes/               health, auth, users, friends, groups, tours
    utils/                validálás, hibák, JSON szerializálás
```

## Adatbázis séma (10 tábla)

`users`, `friend_requests`, `friends`, `groups`, `group_members`, `tours`,
`tour_members`, `tour_signals`, `positions`, `recommendations`.

- A `positions` tábla `geography(Point,4326)` mezőjét trigger tölti ki (`ST_MakePoint`),
  így később PostGIS lekérdezésekkel (távolság, körzet) lehet dolgozni.
- A `friends` tábla szimmetrikus: egy elfogadott barátság két sort kap.
- A `friend_requests` táblán részleges egyedi index védi a duplikált függő kéréseket.

## Biztonsági megjegyzések

- A jelszavakat bcrypt hash-sel tárolja (`BCRYPT_ROUNDS`, alapértelmezés 10).
- A JWT access token élettartama `JWT_EXPIRES_IN` (alap: 7 nap).
  **Következő lépés:** rövid életű access token + refresh token tábla.
- Éles üzemhez kötelező: erős `JWT_SECRET`, HTTPS, szűk `CORS_ORIGIN`, `NODE_ENV=production`.

## Következő lépések (a terv szerint)

1. `positions` POST + Socket.io szoba a valós idejű helyzethez.
2. `recommendations` végpont + OpenAI hívás szerveroldali proxyként (kulcs ne kerüljön az appba).
3. Automatizált tesztek (Jest + supertest) a jelenlegi végpontokra.
