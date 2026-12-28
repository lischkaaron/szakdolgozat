'use strict';

const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');
const config = require('./config');
const { query } = require('./db/pool');

/**
 * Valós idejű csatorna (Socket.io): a túra résztvevői szobákba kerülnek, és a
 * frissen rögzített GPS-pozíciók (`position:update`) azonnal kimennek a szobában
 * lévő többi kliensnek.
 *
 * A kapcsolat a JWT tokennel hitelesített (`handshake.auth.token`), és csak
 * annak a túrának a szobájába lehet belépni, amelynek a felhasználó elfogadott
 * résztvevője.
 */

let io = null;

/** A túra szobájának neve. */
function roomFor(tourId) {
  return `tour:${tourId}`;
}

/** Elfogadott résztvevő-e a felhasználó az adott túrán? */
async function isAcceptedMember(tourId, userId) {
  const result = await query(
    `SELECT 1 FROM tour_members
     WHERE tour_id = $1 AND user_id = $2 AND status = 'accepted'`,
    [tourId, userId],
  );

  return result.rowCount > 0;
}

/**
 * A Socket.io szerver rácsatlakoztatása a HTTP szerverre.
 * @param {import('node:http').Server} httpServer
 */
function initRealtime(httpServer) {
  io = new Server(httpServer, {
    cors: {
      origin: config.corsOrigin === '*'
        ? true
        : config.corsOrigin.split(',').map((origin) => origin.trim()),
    },
  });

  // Hitelesítés a handshake-ben küldött JWT tokennel.
  io.use((socket, next) => {
    const token = socket.handshake.auth ? socket.handshake.auth.token : null;

    if (!token) {
      next(new Error('Hiányzó token.'));
      return;
    }

    try {
      const payload = jwt.verify(token, config.jwt.secret);
      socket.user = { id: payload.sub, email: payload.email };
      next();
    } catch (error) {
      next(new Error('Érvénytelen token.'));
    }
  });

  io.on('connection', (socket) => {
    console.log(`[ws] kapcsolat: ${socket.id} (${socket.user.email})`);

    // Belépés egy túra szobájába: { tourId } -> ack({ ok, error? })
    socket.on('tour:join', async (payload, ack) => {
      try {
        const tourId = payload && typeof payload.tourId === 'string' ? payload.tourId : null;

        if (!tourId) {
          if (typeof ack === 'function') ack({ ok: false, error: 'Hiányzó tourId.' });
          return;
        }

        if (!(await isAcceptedMember(tourId, socket.user.id))) {
          if (typeof ack === 'function') ack({ ok: false, error: 'Nem vagy a túra résztvevője.' });
          return;
        }

        await socket.join(roomFor(tourId));
        console.log(`[ws] ${socket.user.email} belépett: ${roomFor(tourId)}`);
        if (typeof ack === 'function') ack({ ok: true });
      } catch (error) {
        console.warn('[ws] tour:join hiba:', error.message);

        if (typeof ack === 'function') ack({ ok: false, error: 'Szerverhiba.' });
      }
    });

    // Kilépés a túra szobájából: { tourId }
    socket.on('tour:leave', async (payload) => {
      const tourId = payload && typeof payload.tourId === 'string' ? payload.tourId : null;

      if (tourId) {
        await socket.leave(roomFor(tourId));
      }
    });
  });

  console.log('[ws] Socket.io valós idejű csatorna bekapcsolva');
  return io;
}

/**
 * Egy frissen rögzített pozíció kiküldése a túra szobájába.
 * Ha a Socket.io nincs beállítva (pl. teszt), csendben nem tesz semmit.
 */
function broadcastPosition(tourId, position) {
  if (!io) {
    return;
  }

  io.to(roomFor(tourId)).emit('position:update', { tourId, position });
}

module.exports = { initRealtime, broadcastPosition };
