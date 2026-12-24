import { controller, pack, unpack } from './transfer.mjs';
import { Pair, Configure } from './pairing.mjs';
import { randomBytes } from 'node:crypto';
import * as fs from 'node:fs';
import { catalog, acceptReading, valid } from './discovery.mjs';
import { MeshCrypto } from './vendor/crypto.mts';
import { brightnessPacket, cctPacket, powerPacket, readStatePacket, decodeState } from './vendor/telink.mts';
import { DatabaseSync } from 'node:sqlite';
import { homedir } from 'node:os';
import { mkdirSync } from 'node:fs';
import { createInterface } from 'node:readline';
const emit = (obj) => console.log(JSON.stringify(obj));
const windows = process.platform === 'win32' || process.env.LIGHTSTUDIO_WINDOWS_TEST === '1';
const base = windows ? process.env.APPDATA + '/' : homedir() + '/Library/Application Support/';
const dir = windows ? process.env.LOCALAPPDATA + '/Amaran Mini' : base + 'Verge Bar';
if (!windows) process.umask(0o077);
mkdirSync(dir, { recursive: true, mode: 0o700 });
const db = new DatabaseSync(dir + '/controller.sqlite');
db.exec(
  'CREATE TABLE IF NOT EXISTS pairing(net TEXT PRIMARY KEY, app TEXT, address INTEGER, seq INTEGER, rx INTEGER)',
);
let row = db.prepare('SELECT * FROM pairing').get();
if (!row) {
  db.prepare('INSERT INTO pairing VALUES (?,?,0,0,-1)').run(
    randomBytes(16).toString('hex'),
    randomBytes(16).toString('hex'),
  );
  row = db.prepare('SELECT * FROM pairing').get();
}
db.exec(
  'CREATE TABLE IF NOT EXISTS enrolled(address INTEGER PRIMARY KEY,key TEXT,name TEXT,done INTEGER DEFAULT 0); CREATE TABLE IF NOT EXISTS mesh_info(id INTEGER PRIMARY KEY,iv INTEGER)',
);
run(row);
function run(row) {
  let session,
    config,
    tries = 0;
  const reserve = (n) =>
    db.prepare('UPDATE pairing SET seq=seq+? WHERE seq+?<=16777215 RETURNING seq').get(n, n).seq - n + 1;
  function enroll(name) {
    const address = Array.from({ length: 1000 }, (_, i) => 0x7000 - 16 * i).find(
      (a) => ![...devices.keys()].some((k) => k >= a - 15 && k < a + 16),
    );
    if (!address) throw Error('No address available');
    const index = iv ?? db.prepare('SELECT iv FROM mesh_info WHERE id=1').get()?.iv ?? 0;
    session = new Pair(
      (p) => emit({ pairWrite: joinPacket(p) }),
      (key) => {
        db.exec('BEGIN IMMEDIATE');
        db.prepare('INSERT INTO enrolled(address,key,name) VALUES(?,?,?)').run(address, key, name);
        db.prepare('INSERT INTO fixtures_local VALUES(?,?,-1)').run(address, name);
        db.exec('COMMIT');
        devices.set(address, name);
      },
      row.net,
      address,
      index,
    );
  }
  function joinPacket(data) {
    return Buffer.concat([Buffer.from([3]), data]).toString('base64');
  }
  function configure() {
    const d = db.prepare('SELECT * FROM enrolled WHERE done=0 ORDER BY address LIMIT 1').get();
    if (!d) return;
    tries = 0;
    emit({ setupStatus: 'Configuring ' + d.name });
    config = new Configure(
      mesh,
      source,
      iv,
      reserve,
      (p) => emit({ write: p.toString('base64') }),
      row.app,
      d,
      () => {
        db.prepare('UPDATE enrolled SET done=1 WHERE address=?').run(d.address);
        config = null;
        emit({ setupStatus: 'Configured · Waiting for status' });
        refresh();
        poll();
      },
    );
  }
  let mesh = new MeshCrypto(row.net, row.app);
  let source = controller(db);
  if (windows && row.address && source === 0x7ffe) source = 0x7ffd;
  let devices,
    queue = [],
    timer,
    cursor = 0;
  function refresh() {
    devices = catalog(db, row, base + 'amaran Desktop/', fs, DatabaseSync);
    emit({ primary: row.address, devices: [...devices].map(([id, name]) => ({ id, name })) });
  }
  refresh();
  function poll() {
    if (phase !== 3 || queue.length) return;
    const ids = [...devices.keys()];
    for (let n = 0; n < Math.min(8, ids.length); n++) queue.push(ids[cursor++ % ids.length]);
    function next() {
      if (phase !== 3 || !queue.length) return;
      transmit(readStatePacket(), false, queue.shift());
      if (queue.length) timer = setTimeout(next, 160);
    }
    next();
  }
  let iv,
    phase = 0;
  function transmit(payload, proxy = false, target = 0) {
    const seq = reserve(1);
    const transport = proxy
      ? payload
      : mesh.access(Buffer.concat([Buffer.from([0x26]), payload]), seq, source, target, iv);
    const bytes = mesh.network(
      { source, destination: proxy ? 0 : target, sequence: seq, iv, control: proxy, transport },
      proxy,
    );
    emit({ write: Buffer.concat([Buffer.from([proxy ? 2 : 0]), bytes]).toString('base64') });
  }
  function receive(bytes) {
    const kind = bytes[0],
      data = bytes.subarray(1);
    if (kind === 1) {
      const index = mesh.readBeacon(data);
      if (!phase || iv !== index) {
        iv = index;
        db.prepare('INSERT OR REPLACE INTO mesh_info VALUES(1,?)').run(iv);
        phase = 1;
        transmit(Buffer.from([0, 0]), true);
      }
      return;
    }
    if (!phase || ![0, 2].includes(kind)) return;
    const msg = mesh.readNetwork(data, iv, kind === 2),
      t = msg.transport;
    if (kind === 2) {
      if (phase === 1 && t.equals(Buffer.from([3, 0, 0, 0]))) {
        phase = 2;
        transmit(Buffer.from([1, source >> 8, source & 255, 0, 1]), true);
      } else if (phase === 2 && t.equals(Buffer.from([3, 0, 0, 2]))) {
        phase = 3;
        emit({ status: 'Reading light' });
        configure();
        poll();
      }
      return;
    }
    if (config && msg.source === config.device.address && !msg.control && !(t[0] & 64)) {
      config.receive(msg);
      return;
    }
    if (
      !valid(msg.source) ||
      ![1, source].includes(msg.destination) ||
      msg.control ||
      t[0] !== (64 | mesh.aid)
    )
      return;
    const access = mesh.readAccess(t.subarray(1), msg);
    if (![0x26, 0x27].includes(access[0])) return;
    const state = decodeState(access.subarray(1));
    if (!state || !Number.isFinite(state.intensity) || state.intensity > 1000) return;
    const rx = msg.iv * 16777216 + msg.sequence;
    if (!acceptReading(db, row, devices, msg.source, rx)) return;
    emit({
      id: msg.source,
      name: devices.get(msg.source),
      on: !state.sleep,
      brightness: state.intensity / 10,
      temp: state.cct ?? null,
    });
  }
  createInterface({ input: process.stdin })
    .on('line', (line) => {
      const m = JSON.parse(line);
      if (m.transfer) {
        const reply = result => emit({ transferID: m.transferID, ...result });
        if (config || session || db.prepare('SELECT 1 FROM enrolled WHERE done=0').get())
          return reply({ failure: 'Finish pairing your light first.' });
        if (m.transfer === 'export') {
          if (source !== 0x7ffe && source !== 0x7ffd) return reply({ failure: 'Export from the original computer.' });
          if (!devices.size) return reply({ failure: 'Pair an amaran light before exporting.' });
          try {
            reply({ archive: pack(db, m.password).toString('base64') });
          } catch { reply({ failure: 'Could not export pairing.' }); }
          return;
        }
        if (m.transfer !== 'import') return;
        if (devices.size || phase || source !== 0x7ffe)
          return reply({ failure: 'This computer already has an amaran pairing. Nothing was replaced.' });
        try {
          unpack(db, m.password, Buffer.from(m.archive, 'base64'));
        } catch {
          return reply({ failure: 'Check the file and password. Import requires an unused amaran network.' });
        }
        row = db.prepare('SELECT * FROM pairing').get();
        mesh = new MeshCrypto(row.net, row.app);
        source = controller(db);
        refresh();
        reply({ imported: true });
        return;
      }
      if (m.beginPair || m.pairRx) {
        try {
          if (m.beginPair) enroll(m.beginPair);
          else if (session?.receive(Buffer.from(m.pairRx, 'base64'))) {
            session = null;
            emit({ pairDone: true });
            refresh();
            if (phase === 3) configure();
          }
        } catch (e) {
          session = null;
          emit({
            pairError: e.message.includes('authenticated pairing')
              ? e.message
              : 'Pairing incomplete. Check the selected light.',
          });
        }
        return;
      }
      if (m.cancelPair) {
        session = null;
        return;
      }
      if (m.reset) {
        config = null;
        phase = 0;
        clearTimeout(timer);
        queue = [];
        return;
      }
      if (m.discover) {
        refresh();
        if (phase === 3 && !config) configure();
        if (phase === 3) transmit(readStatePacket(), false, 0xffff);
        return;
      }
      if (m.ad) {
        if (mesh.matchesAdvertisement(Buffer.from(m.ad, 'base64'), [...devices.keys()]))
          emit({ match: m.id });
        return;
      }
      if (m.rx) {
        try {
          receive(Buffer.from(m.rx, 'base64'));
        } catch {
          emit({ status: 'Checking mesh response' });
        }
        return;
      }
      if (phase !== 3) return;
      if (m.poll) {
        if (config && ++tries % 2 === 0) {
          if (tries >= 12) {
            config = null;
            emit({ setupStatus: 'Setup pending · Scan to retry' });
          } else config.repeat();
        }
        poll();
        return;
      }
      if (!devices.has(m.id)) return;
      if (typeof m.on === 'boolean') transmit(powerPacket(m.on), false, m.id);
      else if (m.brightness >= 0 && m.brightness <= 100) {
        const b = Math.round(m.brightness * 10);
        if (m.temp >= 2700 && m.temp <= 6500) transmit(cctPacket(m.temp, b), false, m.id);
        else if (m.temp === undefined) transmit(brightnessPacket(b), false, m.id);
      }
    })
    .on('close', () => process.exit());
}
