// Bluetooth Mesh PB-GATT, algorithm 0, in-band public keys, No OOB.
import { createECDH, randomBytes, timingSafeEqual } from 'node:crypto';
import { cmac, encrypt, nonce } from './vendor/crypto.mts';
const join = (...parts) => Buffer.concat(parts.map((p) => Buffer.from(p)));
const salt = (...parts) => cmac(Buffer.alloc(16), join(...parts));
const derive = (key, s, label) => cmac(cmac(s, key), Buffer.from(label));
function requireValue(ok) {
  if (!ok) throw Error('Unexpected provisioning response');
}
export class Pair {
  constructor(send, save, net, address, iv) {
    Object.assign(this, { send, save, net, address, iv });
    this.ec = createECDH('prime256v1');
    this.pub = this.ec.generateKeys().subarray(1);
    this.random = randomBytes(16);
    this.next = 1;
    this.send(Buffer.from([0, 5]));
  }
  receive(pdu) {
    const opcode = pdu[0],
      body = pdu.subarray(1);
    requireValue(opcode === this.next);
    switch (opcode) {
      case 1: {
        requireValue(body.length === 11 && body[0] > 0 && body[0] <= 16 && body.readUInt16BE(1) & 1);
        if (body.subarray(4).some((v) => v !== 0))
          throw Error('This light needs an authenticated pairing method');
        const start = Buffer.alloc(5);
        this.prefix = join([5], body, start, this.pub);
        this.next = 3;
        this.send(join([2], start));
        this.send(join([3], this.pub));
        break;
      }
      case 3:
        requireValue(body.length === 64 && !body.equals(this.pub));
        this.secret = this.ec.computeSecret(join([4], body));
        this.cs = salt(this.prefix, body);
        this.ck = derive(this.secret, this.cs, 'prck');
        this.confirm = cmac(this.ck, join(this.random, Buffer.alloc(16)));
        this.next = 5;
        this.send(join([5], this.confirm));
        break;
      case 5:
        requireValue(body.length === 16 && !body.equals(this.confirm));
        this.other = body;
        this.next = 6;
        this.send(join([6], this.random));
        break;
      case 6: {
        requireValue(
          body.length === 16 && timingSafeEqual(this.other, cmac(this.ck, join(body, Buffer.alloc(16)))),
        );
        const ps = salt(this.cs, this.random, body);
        const key = derive(this.secret, ps, 'prsk'),
          iv = derive(this.secret, ps, 'prsn').subarray(3);
        const data = Buffer.alloc(25);
        Buffer.from(this.net, 'hex').copy(data);
        data.writeUInt32BE(this.iv, 19);
        data.writeUInt16BE(this.address, 23);
        const ciphertext = encrypt(key, iv, data, 8);
        this.save(derive(this.secret, ps, 'prdk').toString('hex'));
        this.next = 8;
        this.send(join([7], ciphertext));
        break;
      }
      case 8:
        requireValue(body.length === 0);
        this.next = -1;
        return true;
      default:
        throw Error('Invalid state');
    }
    return false;
  }
}

// Configure the primary element's application key and vendor model through the proxy.
export class Configure {
  constructor(mesh, source, iv, reserve, write, app, device, finish) {
    Object.assign(this, { mesh, source, iv, reserve, write, app, device, finish });
    this.parts = new Map();
    this.stage = 0;
    this.repeat();
  }
  network(seq, transport, control = false) {
    const packet = this.mesh.network({
      source: this.source,
      destination: this.device.address,
      sequence: seq,
      iv: this.iv,
      transport,
      control,
    });
    this.write(join([0], packet));
  }
  repeat() {
    const d = this.device;
    const bind = [0x80, 0x3d, d.address & 255, d.address >> 8, 0, 0];
    const data =
      this.stage === 0
        ? Buffer.from([0x80, 8, 0])
        : this.stage === 1
          ? join([0, 0, 0, 0], Buffer.from(this.app, 'hex'))
          : join(bind, this.model);
    if (data.length <= 11) {
      const seq = this.reserve(1);
      this.network(seq, this.mesh.deviceAccess(d.key, data, seq, this.source, d.address, this.iv));
    } else {
      const count = Math.ceil((data.length + 4) / 12),
        seq = this.reserve(count);
      const enc = encrypt(Buffer.from(d.key, 'hex'), nonce(2, 0, seq, this.source, d.address, this.iv), data);
      for (let i = 0; i < count; i++) {
        const head = Buffer.alloc(4);
        head[0] = 128;
        head.writeUIntBE(((seq & 8191) << 10) | (i << 5) | (count - 1), 1, 3);
        this.network(seq + i, join(head, enc.subarray(i * 12, i * 12 + 12)));
      }
    }
  }
  receive(msg) {
    if (msg.source !== this.device.address || msg.destination !== this.source || msg.control) return;
    const t = msg.transport;
    if ((t[0] & 127) !== 0) return;
    let data;
    if (t[0] === 0) data = this.mesh.readDeviceAccess(this.device.key, t.subarray(1), msg);
    else {
      const h = t.readUIntBE(1, 3),
        zero = (h >> 10) & 8191,
        index = (h >> 5) & 31,
        count = 1 + (h & 31);
      if (index >= count) return;
      let seq = (msg.sequence & ~8191) | zero;
      if (seq > msg.sequence) seq -= 8192;
      const parts = this.parts.get(seq) ?? new Map();
      parts.set(index, t.subarray(4));
      this.parts.set(seq, parts);
      if (parts.size !== count) return;
      this.parts.delete(seq);
      data = this.mesh.readDeviceAccess(
        this.device.key,
        join(...Array.from({ length: count }, (_, i) => parts.get(i))),
        msg,
        seq,
        !!(h & 0x800000),
      );
      const ack = Buffer.alloc(7);
      ack.writeUInt16BE(zero << 2, 1);
      ack.writeUInt32BE(2 ** count - 1, 3);
      this.network(this.reserve(1), ack, true);
    }
    if (this.stage === 0 && data[0] === 2 && data[1] === 0) {
      const offset = 16 + data[14] * 2;
      if (!data[15] || data.length < offset + 4) return;
      this.model = data.subarray(offset, offset + 4);
    } else if (this.stage === 1 && data.readUInt16BE() === 0x8003 && data[2] === 0 && data.length === 6) {
      if (data.subarray(3).some((x) => x !== 0)) return;
    } else if (
      this.stage === 2 &&
      data.readUInt16BE() === 0x803e &&
      data[2] === 0 &&
      data.readUInt16LE(3) === this.device.address &&
      data.readUInt16LE(5) === 0 &&
      data.subarray(7).equals(this.model)
    ) {
      this.finish();
      return;
    } else return;
    this.stage++;
    this.repeat();
  }
}
