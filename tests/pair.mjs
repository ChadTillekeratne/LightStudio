import assert from 'node:assert/strict';
import { createECDH, randomBytes } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import * as fs from 'node:fs';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
const root = pathToFileURL(resolve(process.argv[2] || 'src/Mesh')).href;
const { Pair, Configure } = await import(root + '/pairing.mjs');
const { catalog, acceptReading } = await import(root + '/discovery.mjs');
const { MeshCrypto, cmac, encrypt, decrypt, nonce } = await import(root + '/vendor/crypto.mts');
const net = randomBytes(16).toString('hex'),
  app = randomBytes(16).toString('hex');
const mesh = new MeshCrypto(net, app),
  addr = 0x7000,
  source = 0x7ffe,
  iv = 0;
const cat = (...a) => Buffer.concat(a.map((x) => Buffer.from(x)));
const hash = (...a) => cmac(Buffer.alloc(16), cat(...a));
let key;
for (const fail of [true, false]) {
  let saved = false;
  const out = [];
  const pair = new Pair(
    (x) => out.push(x),
    (k) => {
      saved = true;
      key = k;
    },
    net,
    addr,
    iv,
  );
  const capabilities = Buffer.from('010100010000000000000000', 'hex');
  const invite = out.shift();
  pair.receive(capabilities);
  const start = out.shift(),
    controller = out.shift().subarray(1);
  const light = createECDH('prime256v1'),
    pub = light.generateKeys().subarray(1);
  const secret = light.computeSecret(cat([4], controller));
  const k = (salt, label) => cmac(cmac(salt, secret), Buffer.from(label));
  const salt = hash(invite.subarray(1), capabilities.subarray(1), start.subarray(1), controller, pub);
  const conf = k(salt, 'prck');
  pair.receive(cat([3], pub));
  const check = out.shift().subarray(1),
    rand = randomBytes(16);
  pair.receive(cat([5], cmac(conf, cat(rand, Buffer.alloc(16)))));
  const from = out.shift().subarray(1);
  assert.deepEqual(check, cmac(conf, cat(from, Buffer.alloc(16))));
  if (fail) {
    assert.throws(() => pair.receive(cat([6], randomBytes(16))));
    assert.equal(saved, false);
    continue;
  }
  pair.receive(cat([6], rand));
  const ps = hash(salt, from, rand);
  const plain = decrypt(k(ps, 'prsk'), k(ps, 'prsn').subarray(3), out.shift().subarray(1), 8);
  assert.equal(plain.subarray(0, 16).toString('hex'), net);
  assert.equal(plain.readUInt16BE(23), addr);
  assert.equal(k(ps, 'prdk').toString('hex'), key);
  assert.equal(pair.receive(Buffer.from([8])), true);
}
const sent = [];
let seq = 1,
  done = false;
const cfg = new Configure(
  mesh,
  source,
  iv,
  (n) => {
    const s = seq;
    seq += n;
    return s;
  },
  (p) => sent.push(mesh.readNetwork(p.subarray(1), iv)),
  app,
  { address: addr, key },
  () => (done = true),
);
function unpack(msg) {
  return mesh.readDeviceAccess(key, msg.transport.subarray(1), msg);
}
assert.equal(unpack(sent.shift()).toString('hex'), '800800');
const response = (hex, n) =>
  cfg.receive({
    source: addr,
    destination: source,
    sequence: n,
    iv,
    transport: mesh.deviceAccess(key, Buffer.from(hex, 'hex'), n, addr, source, iv),
  });
const composition = Buffer.from('020011020102333369000a000000000111020000', 'hex');
const ciphertext = encrypt(Buffer.from(key, 'hex'), nonce(2, 0, 10, addr, source, iv), composition);
for (const index of [0, 1]) {
  cfg.receive({
    source: addr,
    destination: source,
    sequence: 10 + index,
    iv,
    transport: cat([128, 0, 40, 1 + (index << 5)], ciphertext.subarray(index * 12, index * 12 + 12)),
  });
}
assert(sent.shift().control);
const segments = sent.splice(0);
assert.equal(segments.length, 2);
assert.equal(
  mesh
    .readDeviceAccess(key, cat(...segments.map((s) => s.transport.subarray(4))), segments[0])
    .toString('hex'),
  '00000000' + app,
);
response('800300000000', 12);
assert.equal(unpack(sent.shift()).toString('hex'), '803d0070000011020000');
response('803e000070000011020000', 13);
assert(done);
const db = new DatabaseSync(':memory:');
db.exec('CREATE TABLE pairing(rx INTEGER); INSERT INTO pairing VALUES(0)');
const row = { address: 2, rx: 17 };
const devices = catalog(db, row, '/nonexistent/', fs, DatabaseSync);
assert(!acceptReading(db, row, devices, 2, 16));
assert(acceptReading(db, row, devices, 3, 2));
assert(acceptReading(db, row, devices, 2, 18));
assert(!acceptReading(db, row, devices, 3, 2));
assert(acceptReading(db, row, devices, 3, 3));
assert.equal(devices.size, 2);
console.log(
  'Simulated pairing, failed confirmation, configuration, model binding, independent device counters passed',
);
