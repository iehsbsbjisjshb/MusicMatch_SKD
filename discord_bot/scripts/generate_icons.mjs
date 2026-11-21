import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ASSETS_DIR = path.resolve(__dirname, '..', 'assets');
const ICONS_DIR = path.join(ASSETS_DIR, 'icons');

fs.mkdirSync(ICONS_DIR, { recursive: true });

// --- Minimal PNG encoder (RGBA 8-bit) ---
const CRC_TABLE = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) {
    c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  CRC_TABLE[n] = c >>> 0;
}

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const typeBuf = Buffer.from(type, 'ascii');
  const lenBuf = Buffer.alloc(4);
  lenBuf.writeUInt32BE(data.length, 0);
  const crcInput = Buffer.concat([typeBuf, data]);
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(crcInput), 0);
  return Buffer.concat([lenBuf, crcInput, crcBuf]);
}

function encodePNG(width, height, rgba) {
  const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0;
    rgba.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }

  const compressed = zlib.deflateSync(raw, { level: 9 });
  return Buffer.concat([
    signature,
    chunk('IHDR', ihdr),
    chunk('IDAT', compressed),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// --- 2D Signed Distance Field primitives in normalized [-1, 1] coords ---
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const length2 = (x, y) => Math.hypot(x, y);

function sdCircle(px, py, cx, cy, r) {
  return Math.hypot(px - cx, py - cy) - r;
}

function sdRoundBox(px, py, cx, cy, hw, hh, r) {
  const qx = Math.abs(px - cx) - hw + r;
  const qy = Math.abs(py - cy) - hh + r;
  return length2(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
}

function sdSegment(px, py, ax, ay, bx, by, r) {
  const pax = px - ax;
  const pay = py - ay;
  const bax = bx - ax;
  const bay = by - ay;
  const denom = bax * bax + bay * bay || 1e-6;
  const h = clamp((pax * bax + pay * bay) / denom, 0, 1);
  return Math.hypot(pax - bax * h, pay - bay * h) - r;
}

function sdTriangle(px, py, ax, ay, bx, by, cx, cy, round = 0.04) {
  const edges = [
    [ax, ay, bx, by],
    [bx, by, cx, cy],
    [cx, cy, ax, ay],
  ];
  let minDist2 = Infinity;
  let allSame = true;
  let firstSign = 0;

  for (const [x0, y0, x1, y1] of edges) {
    const ex = x1 - x0;
    const ey = y1 - y0;
    const wx = px - x0;
    const wy = py - y0;
    const proj = clamp((wx * ex + wy * ey) / (ex * ex + ey * ey || 1e-6), 0, 1);
    const dx = wx - ex * proj;
    const dy = wy - ey * proj;
    const d2 = dx * dx + dy * dy;
    if (d2 < minDist2) minDist2 = d2;

    const cross = ex * wy - ey * wx;
    const sign = cross >= 0 ? 1 : -1;
    if (firstSign === 0) firstSign = sign;
    else if (sign !== firstSign) allSame = false;
  }
  const d = Math.sqrt(minDist2);
  return (allSame ? -d : d) - round;
}

function sdArc(px, py, cx, cy, r, startAngle, endAngle, thickness) {
  const dx = px - cx;
  const dy = py - cy;
  let ang = Math.atan2(dy, dx);
  while (ang < startAngle) ang += Math.PI * 2;
  const span = endAngle - startAngle;
  let d;
  if (ang <= endAngle) {
    d = Math.abs(Math.hypot(dx, dy) - r);
  } else {
    const ax = cx + Math.cos(startAngle) * r;
    const ay = cy + Math.sin(startAngle) * r;
    const bx = cx + Math.cos(endAngle) * r;
    const by = cy + Math.sin(endAngle) * r;
    d = Math.min(Math.hypot(px - ax, py - ay), Math.hypot(px - bx, py - by));
  }
  return d - thickness;
}

function renderIcon(size, drawFn) {
  const rgba = Buffer.alloc(size * size * 4);
  const aa = 2.0 / size;
  const sub = [
    [-0.25, -0.25],
    [0.25, -0.25],
    [-0.25, 0.25],
    [0.25, 0.25],
  ];

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let rSum = 0;
      let gSum = 0;
      let bSum = 0;
      let aSum = 0;

      for (const [ox, oy] of sub) {
        const nx = ((x + 0.5 + ox) / size) * 2 - 1;
        const ny = ((y + 0.5 + oy) / size) * 2 - 1;
        const col = drawFn(nx, ny, aa);
        rSum += col[0];
        gSum += col[1];
        bSum += col[2];
        aSum += col[3];
      }

      const idx = (y * size + x) * 4;
      const aAvg = aSum * 0.25;
      if (aAvg > 0.001) {
        rgba[idx] = Math.round(clamp(rSum / (aSum || 1), 0, 255));
        rgba[idx + 1] = Math.round(clamp(gSum / (aSum || 1), 0, 255));
        rgba[idx + 2] = Math.round(clamp(bSum / (aSum || 1), 0, 255));
        rgba[idx + 3] = Math.round(clamp(aAvg * 255, 0, 255));
      }
    }
  }
  return encodePNG(size, size, rgba);
}

function coverage(sd, aa) {
  return clamp(0.5 - sd / aa, 0, 1);
}

function monoWhite(sdFn) {
  return (x, y, aa) => {
    const a = coverage(sdFn(x, y), aa);
    return [255 * a, 255 * a, 255 * a, a];
  };
}

function layerColors(layers) {
  return (x, y, aa) => {
    let outR = 0;
    let outG = 0;
    let outB = 0;
    let outA = 0;
    for (const [sdFn, rgb] of layers) {
      const a = coverage(sdFn(x, y), aa);
      if (a <= 0) continue;
      outR = rgb[0] * a + outR * (1 - a);
      outG = rgb[1] * a + outG * (1 - a);
      outB = rgb[2] * a + outB * (1 - a);
      outA = a + outA * (1 - a);
    }
    return [outR, outG, outB, outA];
  };
}

const WHITE = [255, 255, 255];
const CYAN = [0, 229, 255];

const iconSpecs = {
  mm_play: monoWhite((x, y) => sdTriangle(x, y, -0.34, -0.52, 0.56, 0.0, -0.34, 0.52, 0.07)),
  mm_pause: monoWhite((x, y) =>
    Math.min(
      sdRoundBox(x, y, -0.26, 0, 0.14, 0.50, 0.07),
      sdRoundBox(x, y, 0.26, 0, 0.14, 0.50, 0.07)
    )
  ),
  mm_next: monoWhite((x, y) =>
    Math.min(
      sdTriangle(x, y, -0.52, -0.44, 0.20, 0.0, -0.52, 0.44, 0.05),
      sdRoundBox(x, y, 0.44, 0, 0.11, 0.46, 0.055)
    )
  ),
  mm_prev: monoWhite((x, y) =>
    Math.min(
      sdTriangle(x, y, 0.52, -0.44, -0.20, 0.0, 0.52, 0.44, 0.05),
      sdRoundBox(x, y, -0.44, 0, 0.11, 0.46, 0.055)
    )
  ),
  mm_stop: monoWhite((x, y) => sdRoundBox(x, y, 0, 0, 0.46, 0.46, 0.11)),
  mm_loop: monoWhite((x, y) => {
    const topArc = sdArc(x, y, 0, 0, 0.46, Math.PI * 1.05, Math.PI * 1.92, 0.08);
    const botArc = sdArc(x, y, 0, 0, 0.46, Math.PI * 0.05, Math.PI * 0.92, 0.08);
    const topArrow = sdTriangle(x, y, 0.44, -0.02, 0.22, -0.26, 0.62, -0.28, 0.02);
    const botArrow = sdTriangle(x, y, -0.44, 0.02, -0.22, 0.26, -0.62, 0.28, 0.02);
    return Math.min(topArc, botArc, topArrow, botArrow);
  }),
  mm_loop_one: layerColors([
    [
      (x, y) => {
        const topArc = sdArc(x, y, 0, 0, 0.48, Math.PI * 1.05, Math.PI * 1.92, 0.075);
        const botArc = sdArc(x, y, 0, 0, 0.48, Math.PI * 0.05, Math.PI * 0.92, 0.075);
        const topArrow = sdTriangle(x, y, 0.46, -0.02, 0.24, -0.26, 0.64, -0.28, 0.02);
        const botArrow = sdTriangle(x, y, -0.46, 0.02, -0.24, 0.26, -0.64, 0.28, 0.02);
        return Math.min(topArc, botArc, topArrow, botArrow);
      },
      WHITE,
    ],
    [
      (x, y) =>
        Math.min(
          sdRoundBox(x, y, 0.02, 0.02, 0.07, 0.24, 0.03),
          sdSegment(x, y, -0.09, -0.10, 0.02, -0.20, 0.055)
        ),
      CYAN,
    ],
  ]),
  mm_shuffle: monoWhite((x, y) => {
    const line1 = Math.min(
      sdSegment(x, y, -0.58, -0.34, -0.22, -0.34, 0.075),
      sdSegment(x, y, -0.22, -0.34, 0.22, 0.34, 0.075),
      sdSegment(x, y, 0.22, 0.34, 0.44, 0.34, 0.075)
    );
    const line2 = Math.min(
      sdSegment(x, y, -0.58, 0.34, -0.22, 0.34, 0.075),
      sdSegment(x, y, -0.22, 0.34, 0.22, -0.34, 0.075),
      sdSegment(x, y, 0.22, -0.34, 0.44, -0.34, 0.075)
    );
    const a1 = sdTriangle(x, y, 0.62, -0.34, 0.36, -0.54, 0.36, -0.14, 0.02);
    const a2 = sdTriangle(x, y, 0.62, 0.34, 0.36, 0.14, 0.36, 0.54, 0.02);
    return Math.min(line1, line2, a1, a2);
  }),
  mm_voldown: monoWhite((x, y) => {
    const body = sdRoundBox(x, y, -0.44, 0, 0.16, 0.22, 0.05);
    const cone = sdTriangle(x, y, -0.44, 0, -0.04, -0.42, -0.04, 0.42, 0.04);
    const wave1 = sdArc(x, y, -0.06, 0, 0.32, -0.78, 0.78, 0.075);
    return Math.min(body, cone, wave1);
  }),
  mm_volup: monoWhite((x, y) => {
    const body = sdRoundBox(x, y, -0.50, 0, 0.15, 0.20, 0.05);
    const cone = sdTriangle(x, y, -0.50, 0, -0.12, -0.40, -0.12, 0.40, 0.04);
    const wave1 = sdArc(x, y, -0.14, 0, 0.28, -0.75, 0.75, 0.068);
    const wave2 = sdArc(x, y, -0.14, 0, 0.52, -0.75, 0.75, 0.068);
    return Math.min(body, cone, wave1, wave2);
  }),
  mm_queue: monoWhite((x, y) =>
    Math.min(
      sdRoundBox(x, y, -0.36, -0.36, 0.09, 0.09, 0.045),
      sdRoundBox(x, y, 0.16, -0.36, 0.36, 0.075, 0.04),
      sdRoundBox(x, y, -0.36, 0.0, 0.09, 0.09, 0.045),
      sdRoundBox(x, y, 0.16, 0.0, 0.36, 0.075, 0.04),
      sdRoundBox(x, y, -0.36, 0.36, 0.09, 0.09, 0.045),
      sdRoundBox(x, y, 0.16, 0.36, 0.36, 0.075, 0.04)
    )
  ),
  mm_leave: monoWhite((x, y) => {
    const top = sdSegment(x, y, -0.48, -0.48, -0.02, -0.48, 0.075);
    const left = sdSegment(x, y, -0.48, -0.48, -0.48, 0.48, 0.075);
    const bot = sdSegment(x, y, -0.48, 0.48, -0.02, 0.48, 0.075);
    const shaft = sdSegment(x, y, -0.10, 0, 0.38, 0, 0.075);
    const tip = sdTriangle(x, y, 0.62, 0, 0.30, -0.26, 0.30, 0.26, 0.02);
    return Math.min(top, left, bot, shaft, tip);
  }),
  mm_music: layerColors([
    [
      (x, y) =>
        Math.min(
          sdCircle(x, y, -0.26, 0.34, 0.19),
          sdCircle(x, y, 0.30, 0.22, 0.19),
          sdSegment(x, y, -0.12, 0.34, -0.12, -0.38, 0.065),
          sdSegment(x, y, 0.44, 0.22, 0.44, -0.50, 0.065),
          sdSegment(x, y, -0.12, -0.38, 0.44, -0.50, 0.085)
        ),
      CYAN,
    ],
  ]),
};

for (const [name, fn] of Object.entries(iconSpecs)) {
  const png = renderIcon(128, fn);
  fs.writeFileSync(path.join(ICONS_DIR, `${name}.png`), png);
}

// Render sleek 512x512 Bot Avatar
const avatarPng = renderIcon(512, (x, y, aa) => {
  const r = Math.hypot(x, y);
  // Dark cosmic obsidian base with purple-cyan radial sheen
  const t = clamp((x + y + 2) / 4, 0, 1);
  let baseR = 16 + 22 * (1 - t);
  let baseG = 14 + 14 * (1 - t);
  let baseB = 34 + 36 * t;

  // Inner subtle vinyl rings
  const ring1 = coverage(Math.abs(r - 0.68) - 0.015, aa);
  baseR = baseR * (1 - ring1 * 0.25) + 0 * (ring1 * 0.25);
  baseG = baseG * (1 - ring1 * 0.25) + 229 * (ring1 * 0.25);
  baseB = baseB * (1 - ring1 * 0.25) + 255 * (ring1 * 0.25);

  // Outer glowing gradient ring (cyan #00E5FF to blurple #7C4DFF)
  const outerRing = coverage(Math.abs(r - 0.84) - 0.045, aa);
  const gradT = clamp((x + 1) / 2, 0, 1);
  const ringR = 0 * (1 - gradT) + 124 * gradT;
  const ringG = 229 * (1 - gradT) + 77 * gradT;
  const ringB = 255 * (1 - gradT) + 255 * gradT;

  baseR = baseR * (1 - outerRing) + ringR * outerRing;
  baseG = baseG * (1 - outerRing) + ringG * outerRing;
  baseB = baseB * (1 - outerRing) + ringB * outerRing;

  // Equalizer bars & Music Note core
  const noteSd = Math.min(
    sdCircle(x, y, -0.22, 0.24, 0.14),
    sdCircle(x, y, 0.22, 0.15, 0.14),
    sdSegment(x, y, -0.11, 0.24, -0.11, -0.32, 0.05),
    sdSegment(x, y, 0.33, 0.15, 0.33, -0.41, 0.05),
    sdSegment(x, y, -0.11, -0.32, 0.33, -0.41, 0.068)
  );
  const barL = sdRoundBox(x, y, -0.50, 0.02, 0.045, 0.20, 0.03);
  const barR = sdRoundBox(x, y, 0.52, -0.02, 0.045, 0.24, 0.03);

  const symA = coverage(Math.min(noteSd, barL, barR), aa);
  const finalR = baseR * (1 - symA) + 255 * symA;
  const finalG = baseG * (1 - symA) + 255 * symA;
  const finalB = baseB * (1 - symA) + 255 * symA;

  return [finalR, finalG, finalB, 1.0];
});

fs.writeFileSync(path.join(ASSETS_DIR, 'bot_avatar.png'), avatarPng);
console.log(`Generated ${Object.keys(iconSpecs).length} PNG icons + bot_avatar.png in ${ASSETS_DIR}`);
