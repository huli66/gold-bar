// 原型：验证京东金融 MQTT 行情推送链路（无登录）
const fs = require('fs'), vm = require('vm'), crypto = require('crypto'), zlib = require('zlib');
const path = require('path');

const APP_CODE = 'GWFV3DsmQr';
const HOST = 'wss://np-wss-mqtt.jd.com:443/mqtt';
const PREFIX = 'https://ms.jr.jd.com/gw2/generic/ImServer/h5/m';
const TOPICS = ['/normal/stock/community_h5/SGE-Au99.99', '/normal/stock/community_h5/WG-XAUUSD'];
const CHARS = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';
const rnd = n => Array.from({ length: n }, () => CHARS[Math.floor(Math.random() * CHARS.length)]).join('');

// 在沙箱里加载官方 SummerCryptico（SM2+SM4 信封加密）
let SUMMER_SRC = '';
function loadSummer() {
  const store = {};
  const sb = { console, navigator: { appName: 'Netscape', userAgent: 'Mozilla/5.0' },
    localStorage: { getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = String(v); } },
    Uint8Array, Uint32Array, ArrayBuffer, Array, Math, Date, Promise, Error, setTimeout,
    atob: s => Buffer.from(s, 'base64').toString('binary'), btoa: s => Buffer.from(s, 'binary').toString('base64'),
    crypto: crypto.webcrypto };
  sb.window = sb; sb.self = sb; sb.globalThis = sb;
  vm.createContext(sb);
  vm.runInContext(SUMMER_SRC, sb);
  return sb.SummerCryptico;
}

const aesKey = rnd(16);
function enc(buf) { // [16][iv][AES-128-CBC/PKCS7]
  const iv = rnd(16), c = crypto.createCipheriv('aes-128-cbc', aesKey, iv);
  return Buffer.concat([Buffer.from([16]), Buffer.from(iv), c.update(buf), c.final()]);
}
function dec(buf) {
  const n = buf[0], iv = buf.subarray(1, 1 + n), d = crypto.createDecipheriv('aes-128-cbc', aesKey, iv);
  return Buffer.concat([d.update(buf.subarray(1 + n)), d.final()]);
}
const post = async (url, body) => (await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json;charset=UTF-8' }, body: body ? JSON.stringify(body) : undefined })).json();

// --- 极简 MQTT 3.1.1 编解码 ---
const str = s => { const b = Buffer.from(s); const l = Buffer.alloc(2); l.writeUInt16BE(b.length); return Buffer.concat([l, b]); };
const varlen = n => { const o = []; do { let d = n % 128; n = Math.floor(n / 128); if (n > 0) d |= 128; o.push(d); } while (n > 0); return Buffer.from(o); };
const pkt = (h, body) => Buffer.concat([Buffer.from([h]), varlen(body.length), body]);

(async () => {
  // 官方加密脚本运行时下载，不落盘
  SUMMER_SRC = await (await fetch('https://jrsecstatic.jdpay.com/jr-sec-dev-static/summer-cryptico-h5.min.js')).text();
  const S = loadSummer();
  const pub = (await post(PREFIX + '/getSMPublicKeyByAlias')).resultData.data;
  const info = { timestamp: Date.now(), appCode: APP_CODE, aesKey, appAuthKey: '', userId: '', deviceType: 'h5', url: null, extInfo: { scene: '' } };
  const encryptParam = S.encryptData(pub, JSON.stringify(info));
  const tk = await post(PREFIX + '/getPCToken', { encryptParam });
  console.log('getPCToken ->', JSON.stringify(tk).slice(0, 300));
  const password = tk.data || tk.resultData.data;

  const clientId = enc(Buffer.from(rnd(32))).toString('hex');
  const ws = new WebSocket(HOST, ['mqtt']);
  ws.binaryType = 'arraybuffer';
  let acc = Buffer.alloc(0), n = 0;
  ws.onopen = () => {
    console.log('ws open');
    const body = Buffer.concat([str('MQTT'), Buffer.from([4, 0xC2, 0, 15]), str(clientId), str(APP_CODE), str(password)]);
    ws.send(pkt(0x10, body));
  };
  ws.onerror = e => console.log('ws error', e.message);
  ws.onclose = e => { console.log('ws close', e.code, e.reason); process.exit(0); };
  ws.onmessage = ev => {
    acc = Buffer.concat([acc, Buffer.from(ev.data)]);
    for (;;) {
      if (acc.length < 2) return;
      let len = 0, mul = 1, i = 1, b;
      do { if (i >= acc.length) return; b = acc[i++]; len += (b & 127) * mul; mul *= 128; } while (b & 128);
      if (acc.length < i + len) return;
      const type = acc[0] >> 4, body = acc.subarray(i, i + len); acc = acc.subarray(i + len);
      if (type === 2) {
        console.log('CONNACK rc=', body[1]);
        if (body[1] !== 0) return;
        const subs = Buffer.concat([Buffer.from([0, 1]), ...TOPICS.map(t => Buffer.concat([str(enc(Buffer.from(t)).toString('hex')), Buffer.from([0])]))]);
        ws.send(pkt(0x82, subs));
        setInterval(() => ws.send(Buffer.from([0xC0, 0])), 15000);
      } else if (type === 9) console.log('SUBACK', [...body.subarray(2)]);
      else if (type === 3) {
        const tl = body.readUInt16BE(0), topicHex = body.subarray(2, 2 + tl).toString();
        const payload = body.subarray(2 + tl);
        try {
          const topic = dec(Buffer.from(topicHex, 'hex')).toString();
          const text = zlib.unzipSync(dec(payload)).toString();
          console.log(new Date().toISOString().slice(11, 23), topic, n < 2 ? text : text.slice(0, 160));
        } catch (e) { console.log('decode fail', e.message, topicHex.slice(0, 40), payload.length); }
        if (++n >= 14) process.exit(0);
      }
    }
  };
  setTimeout(() => { console.log('timeout, msgs=', n); process.exit(0); }, 50000);
})().catch(e => { console.error('ERR', e); process.exit(1); });
