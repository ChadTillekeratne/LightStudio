import { randomBytes, scryptSync, createCipheriv, createDecipheriv } from 'node:crypto';
import { valid } from './discovery.mjs';

const header = Buffer.from('LSPAIR01');
const limit = 1024 * 1024;
const primary = 0x7ffe;
const derive = (password, salt) => scryptSync(password.normalize('NFC'), salt, 32, {
  N: 131072, r: 8, p: 1, maxmem: 192 * 1024 * 1024,
});

export function controller(db) {
  db.exec('CREATE TABLE IF NOT EXISTS controllers(address INTEGER PRIMARY KEY, local INTEGER NOT NULL)');
  return db.prepare('SELECT address FROM controllers WHERE local=1').get()?.address ?? primary;
}

function check({ net, app, source, lights }) {
  if (![net, app].every(k => typeof k === 'string' && /^[a-f0-9]{32}$/i.test(k)) ||
      !Number.isInteger(source) || source < 0x7100 || source > 0x7ffc ||
      !Array.isArray(lights) || !lights.length ||
      !lights.every(l => valid(l.address) && Math.abs(l.address - source) >= 16 &&
        typeof l.name === 'string' && l.name.length <= 512)) throw Error('Invalid pairing');
}

export function pack(db, password) {
  if (typeof password !== 'string' || password.length < 12) throw Error('Password too short');
  db.exec('BEGIN IMMEDIATE');
  try {
    if (controller(db) !== primary) throw Error('Export from original Mac');
    const {net, app} = db.prepare('SELECT net,app FROM pairing').get();
    const lights = db.prepare('SELECT address,name FROM fixtures_local').all();
    const used = new Set(db.prepare('SELECT address FROM controllers').all().map(r => r.address));
    let source = 0x7ffc;
    while (source >= 0x7100 && (used.has(source) || lights.some(l => Math.abs(l.address-source)<16))) source--;
    const payload = {net, app, lights, source};
    check(payload);
    const salt = randomBytes(16), nonce = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', derive(password, salt), nonce);
    cipher.setAAD(header);
    const data = Buffer.concat([header, salt, nonce, cipher.update(JSON.stringify(payload)),
      cipher.final(), cipher.getAuthTag()]);
    if (data.length > limit) throw Error('Too large');
    db.prepare('INSERT INTO controllers VALUES(?,0)').run(source);
    db.exec('COMMIT');
    return data;
  } catch (e) {
    db.exec('ROLLBACK');
    throw e;
  }
}

export function unpack(db, password, data) {
  if (data.length > limit || data.length <= 52 || !data.subarray(0,8).equals(header))
    throw Error('Invalid file');
  const decipher = createDecipheriv('aes-256-gcm', derive(password,data.subarray(8,24)),data.subarray(24,36));
  decipher.setAAD(header);
  decipher.setAuthTag(data.subarray(-16));
  const payload = JSON.parse(Buffer.concat([decipher.update(data.subarray(36,-16)),decipher.final()]).toString());
  check(payload);
  const {net, app, lights, source} = payload;
  db.exec('BEGIN IMMEDIATE');
  try {
    const row = db.prepare('SELECT * FROM pairing').get();
    if (row.address || row.seq || row.rx !== -1 || row.net === net ||
        db.prepare('SELECT 1 FROM fixtures_local UNION ALL SELECT 1 FROM enrolled UNION ALL SELECT 1 FROM controllers UNION ALL SELECT 1 FROM mesh_info').get())
      throw Error('Already paired');
    db.prepare('UPDATE pairing SET net=?,app=?,address=?').run(net,app,lights[0].address);
    db.prepare('INSERT INTO controllers VALUES(?,1)').run(source);
    for (const l of lights) db.prepare('INSERT INTO fixtures_local VALUES(?,?,-1)').run(l.address,l.name);
    db.exec('COMMIT');
  } catch (e) {
    db.exec('ROLLBACK');
    throw e;
  }
}
