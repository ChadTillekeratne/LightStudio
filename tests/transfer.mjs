import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes } from 'node:crypto';
import { controller, pack, unpack } from '../src/Mesh/transfer.mjs';

const random = () => randomBytes(16).toString('hex');
function fresh() {
  const db = new DatabaseSync(':memory:');
  db.exec('CREATE TABLE pairing(net,app,address,seq,rx); CREATE TABLE fixtures_local(address PRIMARY KEY,name,rx); CREATE TABLE enrolled(done); CREATE TABLE mesh_info(iv)');
  db.prepare('INSERT INTO pairing VALUES(?,?,0,0,-1)').run(random(),random());
  controller(db);
  return db;
}
const a = fresh(), b = fresh(), c = fresh();
const password = random();
assert.throws(() => pack(a,password));
a.exec("UPDATE pairing SET address=5,seq=100,rx=99; INSERT INTO fixtures_local VALUES(5,'Test light',99),(7,'Other',100)");
const file = pack(a,password);
const row = db => db.prepare('SELECT * FROM pairing').get();
const original = row(b);
for (const text of [password,row(a).net,row(a).app,'Test light']) assert(!file.includes(text));
assert.throws(() => unpack(b,random(),file));
const bad = Buffer.from(file);
bad[49] ^= 1;
assert.throws(() => unpack(b,password,bad));
assert.deepEqual(row(b),original);
unpack(b,password,file);
assert.equal(row(b).net,row(a).net);
assert.equal(row(b).app,row(a).app);
assert.equal(row(b).seq,0);
assert.equal(row(b).rx,-1);
assert.equal(row(a).seq,100);
assert.equal(b.prepare('SELECT COUNT(*) AS n FROM fixtures_local WHERE rx=-1').get().n,2);
unpack(c,password,pack(a,password));
assert.equal(new Set([controller(a),controller(b),controller(c)]).size,3);
assert.throws(() => pack(b,password));
assert.throws(() => unpack(b,password,file));
assert.throws(() => unpack(a,password,file));
console.log('Encrypted pairing, independent controllers, wrong password, tampering and overwrite checks passed');
