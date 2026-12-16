/**
 * Decode DataMatrix song song cho ảnh tĩnh (zxing-wasm + rxing-wasm).
 * Camera live: KHÔNG bọc ZXingWASM — mobile_scanner + patch multi-pass xử lý.
 */
const ZXING_VER = '2.1.0';
const RXING_VER = '0.5.5';

const BINARIZERS = ['LocalAverage', 'GlobalHistogram', 'FixedThreshold', 'BoolCast'];

/** @type {((imageData: ImageData, options?: object) => Promise<unknown[]>) | null} */
let zxingReadNative = null;

/** @type {Promise<unknown> | null} */
let rxingInit = null;
/** @type {import('https://cdn.jsdelivr.net/npm/rxing-wasm@0.5.5/rxing_wasm.js') | null} */
let rxing = null;

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function loadScript(src) {
  return new Promise((resolve, reject) => {
    const s = document.createElement('script');
    s.src = src;
    s.async = true;
    s.onload = () => resolve();
    s.onerror = () => reject(new Error(`Failed to load ${src}`));
    document.head.appendChild(s);
  });
}

async function ensureZxing() {
  if (zxingReadNative) return;
  if (globalThis.ZXingWASM?.readBarcodes) {
    zxingReadNative = globalThis.ZXingWASM.readBarcodes.bind(globalThis.ZXingWASM);
    return;
  }
  await loadScript(
    `https://cdn.jsdelivr.net/npm/zxing-wasm@${ZXING_VER}/dist/iife/reader/index.js`,
  );
  for (let i = 0; i < 80; i++) {
    if (globalThis.ZXingWASM?.readBarcodes) {
      zxingReadNative = globalThis.ZXingWASM.readBarcodes.bind(globalThis.ZXingWASM);
      return;
    }
    await sleep(50);
  }
  throw new Error('ZXingWASM not available');
}

async function ensureRxing() {
  if (rxing) return rxing;
  if (!rxingInit) {
    rxingInit = import(
      `https://cdn.jsdelivr.net/npm/rxing-wasm@${RXING_VER}/rxing_wasm.js`
    ).then(async (mod) => {
      await mod.default();
      rxing = mod;
      return mod;
    });
  }
  return rxingInit;
}

function collectZxingDataMatrix(results, engine) {
  const hits = [];
  if (!results?.length) return hits;
  for (const r of results) {
    if (!r || r.isValid === false) continue;
    const fmt = String(r.format || '').toLowerCase();
    if (fmt && !fmt.includes('datamatrix') && !fmt.includes('data_matrix')) {
      continue;
    }
    if (!r.text) continue;
    hits.push({ text: r.text, engine });
  }
  return hits;
}

function uniqueHits(list) {
  const seen = new Set();
  const out = [];
  for (const hit of list) {
    if (!hit?.text) continue;
    const text = String(hit.text).replace(/^[\s\uFEFF]+|[\s\uFEFF]+$/g, '');
    if (!text || seen.has(text)) continue;
    seen.add(text);
    out.push({ text, engine: hit.engine || 'unknown' });
  }
  return out;
}

async function settleFlat(tasks) {
  const settled = await Promise.allSettled(tasks);
  const hits = [];
  for (const s of settled) {
    if (s.status !== 'fulfilled' || s.value == null) continue;
    if (Array.isArray(s.value)) hits.push(...s.value);
    else if (s.value.text) hits.push(s.value);
  }
  return hits;
}

async function decodeZxing(imageData, extra = {}) {
  await ensureZxing();
  if (!zxingReadNative || !imageData) return [];
  const label = extra.label;
  const opts = {
    formats: ['DataMatrix'],
    tryHarder: true,
    tryRotate: true,
    tryInvert: true,
    tryDenoise: true,
    tryDownscale: true,
    maxNumberOfSymbols: 255,
  };
  for (const [key, value] of Object.entries(extra)) {
    if (key === 'label') continue;
    opts[key] = value;
  }
  const engine = label || (opts.binarizer ? `zxing:${opts.binarizer}` : 'zxing');
  try {
    const results = await zxingReadNative(imageData, opts);
    return collectZxingDataMatrix(results, engine);
  } catch (_) {
    return [];
  }
}

async function decodeRxing(imageData, label = 'rxing') {
  const mod = await ensureRxing();
  const luma = mod.convert_imagedata_to_luma(imageData);
  const hints = new mod.DecodeHintDictionary();
  hints.set_hint(mod.DecodeHintTypes.PossibleFormats, 'datamatrix');
  hints.set_hint(mod.DecodeHintTypes.TryHarder, 'true');
  hints.set_hint(mod.DecodeHintTypes.AlsoInverted, 'true');
  try {
    const result = mod.decode_barcode_with_hints(
      luma,
      imageData.width,
      imageData.height,
      hints,
      true,
    );
    const text = result?.text?.();
    if (text) {
      result?.free?.();
      return { text, engine: label };
    }
    result?.free?.();
  } catch (_) {
    // không có mã
  }
  return null;
}

function adjustContrast(imageData, contrast = 1.35, invert = false) {
  const { width, height, data } = imageData;
  const out = new ImageData(width, height);
  const bias = 128 * (1 - contrast);
  for (let i = 0; i < data.length; i += 4) {
    let r = data[i];
    let g = data[i + 1];
    let b = data[i + 2];
    r = Math.min(255, Math.max(0, r * contrast + bias));
    g = Math.min(255, Math.max(0, g * contrast + bias));
    b = Math.min(255, Math.max(0, b * contrast + bias));
    if (invert) {
      r = 255 - r;
      g = 255 - g;
      b = 255 - b;
    }
    out.data[i] = r;
    out.data[i + 1] = g;
    out.data[i + 2] = b;
    out.data[i + 3] = data[i + 3];
  }
  return out;
}

function niblackThreshold(imageData, window = 15, k = -0.2) {
  const { width, height, data } = imageData;
  const gray = new Float32Array(width * height);
  for (let i = 0, p = 0; i < data.length; i += 4, p++) {
    gray[p] = 0.299 * data[i] + 0.587 * data[i + 1] + 0.114 * data[i + 2];
  }

  const out = new ImageData(width, height);
  const half = Math.floor(window / 2);

  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      let sum = 0;
      let sumSq = 0;
      let count = 0;
      for (let dy = -half; dy <= half; dy++) {
        for (let dx = -half; dx <= half; dx++) {
          const nx = x + dx;
          const ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
          const v = gray[ny * width + nx];
          sum += v;
          sumSq += v * v;
          count++;
        }
      }
      const mean = sum / count;
      const std = Math.sqrt(Math.max(0, sumSq / count - mean * mean));
      const threshold = mean + k * std;
      const idx = (y * width + x) * 4;
      const v = gray[y * width + x] < threshold ? 0 : 255;
      out.data[idx] = v;
      out.data[idx + 1] = v;
      out.data[idx + 2] = v;
      out.data[idx + 3] = 255;
    }
  }
  return out;
}

function cropRect(imageData, sx, sy, cw, ch) {
  const width = imageData.width;
  const height = imageData.height;
  sx = Math.max(0, Math.min(width - 1, sx));
  sy = Math.max(0, Math.min(height - 1, sy));
  cw = Math.max(32, Math.min(width - sx, cw));
  ch = Math.max(32, Math.min(height - sy, ch));
  const canvas = document.createElement('canvas');
  canvas.width = cw;
  canvas.height = ch;
  const ctx = canvas.getContext('2d');
  const tmp = document.createElement('canvas');
  tmp.width = width;
  tmp.height = height;
  tmp.getContext('2d').putImageData(imageData, 0, 0);
  ctx.drawImage(tmp, sx, sy, cw, ch, 0, 0, cw, ch);
  return ctx.getImageData(0, 0, cw, ch);
}

/** 2×2 có chồng mép — mã nhỏ / nằm góc vẫn được đọc, mã giữa không bị cắt đôi. */
function gridTiles(imageData) {
  const { width, height } = imageData;
  if (Math.max(width, height) < 700) return [];
  const cols = 2;
  const rows = 2;
  const overlap = 0.28;
  const tw = width / cols;
  const th = height / rows;
  const tiles = [];
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const x = Math.max(0, Math.floor(c * tw - tw * overlap));
      const y = Math.max(0, Math.floor(r * th - th * overlap));
      const x2 = Math.min(width, Math.ceil((c + 1) * tw + tw * overlap));
      const y2 = Math.min(height, Math.ceil((r + 1) * th + th * overlap));
      tiles.push(cropRect(imageData, x, y, x2 - x, y2 - y));
    }
  }
  return tiles;
}

function centerCrop(imageData, scale) {
  if (scale >= 0.99) return imageData;
  const { width, height } = imageData;
  const cw = Math.max(32, Math.round(width * scale));
  const ch = Math.max(32, Math.round(height * scale));
  const sx = Math.floor((width - cw) / 2);
  const sy = Math.floor((height - ch) / 2);
  const canvas = document.createElement('canvas');
  canvas.width = cw;
  canvas.height = ch;
  const ctx = canvas.getContext('2d');
  const tmp = document.createElement('canvas');
  tmp.width = width;
  tmp.height = height;
  tmp.getContext('2d').putImageData(imageData, 0, 0);
  ctx.drawImage(tmp, sx, sy, cw, ch, 0, 0, cw, ch);
  return ctx.getImageData(0, 0, cw, ch);
}

/**
 * Decode mọi Data Matrix trong ảnh tĩnh.
 * Trả về mảng {text, engine} (có thể rỗng). Không dùng trên camera live.
 */
async function decodeParallel(imageData, options = {}) {
  const thorough = options.thorough === true;
  const primary = await decodeZxing(imageData, { binarizer: 'LocalAverage' });

  const extraTasks = [];
  const bins = thorough ? BINARIZERS : ['GlobalHistogram'];
  for (const bin of bins) {
    if (bin === 'LocalAverage') continue;
    extraTasks.push(decodeZxing(imageData, { binarizer: bin }));
  }
  extraTasks.push(
    decodeZxing(adjustContrast(imageData, 1.5, false), { label: 'zxing:contrast' }),
  );
  extraTasks.push(
    decodeZxing(adjustContrast(imageData, 1.4, true), { label: 'zxing:invert' }),
  );
  extraTasks.push(decodeRxing(imageData, 'rxing').then((r) => (r ? [r] : [])));

  if (thorough) {
    const pixels = imageData.width * imageData.height;
    if (pixels <= 800 * 800) {
      extraTasks.push(
        decodeRxing(niblackThreshold(imageData), 'rxing:niblack').then((r) =>
          r ? [r] : [],
        ),
      );
    }
    for (const tile of gridTiles(imageData)) {
      extraTasks.push(
        decodeZxing(tile, { binarizer: 'LocalAverage', label: 'zxing:tile' }),
      );
    }
  }

  let more = [];
  if (thorough || primary.length === 0) {
    more = await settleFlat(extraTasks);
  }

  const hits = uniqueHits([...primary, ...more]);
  if (hits.length > 0 || !thorough) return hits;

  const last = [];
  for (const scale of [0.72, 0.5]) {
    const cropped = centerCrop(imageData, scale);
    last.push(
      decodeZxing(cropped, {
        binarizer: 'LocalAverage',
        label: `zxing:crop${Math.round(scale * 100)}`,
      }),
    );
  }
  return uniqueHits([...hits, ...(await settleFlat(last))]);
}

globalThis.ReadDatamatrixMultiDecoder = {
  decodeParallel,
  ensureZxing,
  ensureRxing,
};

// Preload rxing nền (không chặn camera).
ensureRxing().catch(() => {
  console.warn('[ReadDatamatrix] rxing-wasm preload failed — zxing-only for images');
});
