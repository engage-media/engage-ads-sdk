'use strict';

// Publisher backend reference. Never ship keys, issuance or callback logic in the app.
const { randomBytes, createHmac, timingSafeEqual } = require('node:crypto');
const { DatabaseSync } = require('node:sqlite');

function rewardLedger(filename, key, now = Date.now) {
  if (!Buffer.isBuffer(key) || key.length < 32) throw new Error('Expected at least 32 random key bytes');
  const db = new DatabaseSync(filename);
  db.exec(`
    PRAGMA busy_timeout = 5000;
    CREATE TABLE IF NOT EXISTS opportunities (
      id TEXT PRIMARY KEY, account TEXT NOT NULL, placement TEXT NOT NULL,
      points INTEGER NOT NULL, issued INTEGER NOT NULL, expires INTEGER NOT NULL,
      receipt TEXT UNIQUE, granted INTEGER
    ) STRICT;
  `);
  const create = db.prepare('INSERT INTO opportunities (id, account, placement, points, issued, expires) VALUES (?, ?, ?, ?, ?, ?)');
  const confirm = db.prepare(`
    UPDATE OR IGNORE opportunities SET receipt = ?
    WHERE id = ? AND placement = ? AND issued <= ? AND expires > ? AND receipt IS NULL
  `);
  const existing = db.prepare('SELECT id FROM opportunities WHERE receipt = ? AND id = ? AND placement = ?');
  // This row is also the durable credit. There is no second, non-atomic balance update.
  const redeem = db.prepare(`
    UPDATE opportunities SET granted = ?
    WHERE id = ? AND account = ? AND expires > ? AND receipt IS NOT NULL AND granted IS NULL
  `);
  const balance = db.prepare('SELECT coalesce(sum(points), 0) AS points FROM opportunities WHERE account = ? AND granted IS NOT NULL');
  return {
    issue(account, placement, points) {
      if (typeof account !== 'string' || !account || typeof placement !== 'string' || !placement ||
          !Number.isSafeInteger(points) || points < 1) throw new Error('Invalid offer');
      const id = randomBytes(24).toString('base64url');
      const issued = now();
      create.run(id, account, placement, points, issued, issued + 15 * 60_000);
      return id;
    },

    // Only the trusted verification provider may sign the original UTF-8 bytes.
    confirm(raw, signature) {
      if (!Buffer.isBuffer(raw) || raw.length > 4096 ||
          typeof signature !== 'string' || !/^[0-9a-f]{64}$/.test(signature)) return false;
      const expected = createHmac('sha256', key).update(raw).digest();
      if (!timingSafeEqual(expected, Buffer.from(signature, 'hex'))) return false;
      let proof;
      try { proof = JSON.parse(raw.toString('utf8')); } catch { return false; }
      const time = now();
      if (proof?.event !== 'complete' || !Number.isSafeInteger(proof.timestamp) ||
          Math.abs(time - proof.timestamp) > 300_000 || typeof proof.id !== 'string' ||
          typeof proof.placement !== 'string' || typeof proof.receipt !== 'string' ||
          !proof.receipt || proof.receipt.length > 256) return false;
      const { id, receipt, placement, timestamp } = proof;
      confirm.run(receipt, id, placement, timestamp, time);
      return !!existing.get(receipt, id, placement);
    },

    claim(account, id) {
      const time = now();
      return redeem.run(time, id, account, time).changes === 1;
    },
    balance(account) { return balance.get(account).points; },
    close() { db.close(); }
  };
}

module.exports = { rewardLedger };
