import assert from 'node:assert/strict';
import { MeshCrypto } from '../src/Mesh/vendor/crypto.mts';
import { brightnessPacket, cctPacket, powerPacket, decodeState } from '../src/Mesh/vendor/telink.mts';
const sender = new MeshCrypto('11'.repeat(16), '22'.repeat(16));
const fixture = new MeshCrypto('11'.repeat(16), '22'.repeat(16));
let sequence = 0;
function receive(packet) {
  const access = Buffer.concat([Buffer.from([0x26]), packet]);
  const transport = sender.access(access, ++sequence, 32766, 2, 0);
  const message = fixture.readNetwork(
    sender.network({ sequence, transport, source: 32766, destination: 2, iv: 0, control: false }),
    0,
  );
  const bytes = fixture.readAccess(message.transport.subarray(1), message);
  assert.equal(bytes[0], 0x26);
  const data = bytes.subarray(1);
  assert.equal(data[0], data.subarray(1).reduce((x, y) => x + y, 0) & 255);
  return data;
}
for (const on of [false, true]) {
  const d = receive(powerPacket(on));
  assert.equal(d[9], 0x8c);
  assert.equal(d[8], Number(on));
}
for (const b of [0, 90, 100, 350, 650, 1000]) {
  const d = receive(brightnessPacket(b));
  assert.equal(d[9], 0x8f);
  assert.equal(d.readUInt16LE(7) >> 6, b);
  for (const k of [2700, 3000, 3200, 4300, 5600, 6500]) {
    const state = decodeState(receive(cctPacket(k, b)));
    assert.equal(state.cct, k);
    assert.equal(state.intensity, b);
  }
}
console.log(sequence, 'simulated packet checks passed');
