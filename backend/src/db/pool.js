'use strict';

const { Pool } = require('pg');
const config = require('../config');

/**
 * A DATABASE_URL-ből felhős szolgáltatókhoz (Neon, Supabase, Render) illeszkedő
 * kapcsolat-beállítás.
 *
 * Ha a címben `sslmode=require` (vagy verify-ca / verify-full) szerepel, a
 * kapcsolat SSL-en megy (a felhős szolgáltatók általában ezt írják elő), a
 * paramétert pedig kivesszük az URL-ből, hogy a `pg` ne nyomjon miatta
 * elavulási figyelmeztetést. Helyi fejlesztésnél (sslmode nélkül) nincs SSL.
 */
function buildPoolConfig(connectionString) {
  const url = new URL(connectionString);
  const sslMode = (url.searchParams.get('sslmode') || '').toLowerCase();
  const useSsl = sslMode === 'require' || sslMode === 'verify-ca' || sslMode === 'verify-full';

  if (useSsl) {
    url.searchParams.delete('sslmode');
  }

  return {
    connectionString: url.toString(),
    ssl: useSsl ? { rejectUnauthorized: false } : undefined,
    max: 10,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
  };
}

const pool = new Pool(buildPoolConfig(config.databaseUrl));

pool.on('error', (err) => {
  console.error('[db] váratlan pool hiba:', err.message);
});

async function query(text, params) {
  return pool.query(text, params);
}

async function checkConnection() {
  const { rows } = await pool.query('SELECT 1 AS ok');
  return rows[0].ok === 1;
}

module.exports = { pool, query, checkConnection, buildPoolConfig };
