// Generates the native app icon as a real PNG without any image dependency.
// The mark is a lyric sheet: a lifted page with three lines of lyric, the
// middle one lit like a highlighted match, with the beamed eighth-note pair
// (♫) above it, and the cyan spine the lyric cards wear in the list. Painted
// in the app's Solarized Osaka theme. Full-bleed so iOS (apple-touch-icon)
// fills the square and Android (maskable) can crop to its own shape without
// losing the mark. The web PWA icon (scripts/make-icons.mjs in the notas web
// repo) keeps its own artwork.
// Run: node tools/make-icon.mjs
import { deflateSync } from 'node:zlib'
import { mkdirSync, writeFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')

const crcTable = (() => {
  const table = new Uint32Array(256)
  for (let n = 0; n < 256; n++) {
    let c = n
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1
    table[n] = c >>> 0
  }
  return table
})()

function crc32(buf) {
  let c = 0xffffffff
  for (const byte of buf) c = crcTable[(c ^ byte) & 0xff] ^ (c >>> 8)
  return (c ^ 0xffffffff) >>> 0
}

function chunk(type, data) {
  const len = Buffer.alloc(4)
  len.writeUInt32BE(data.length)
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data])
  const crc = Buffer.alloc(4)
  crc.writeUInt32BE(crc32(body))
  return Buffer.concat([len, body, crc])
}

function png(size, rgb) {
  const ihdr = Buffer.alloc(13)
  ihdr.writeUInt32BE(size, 0)
  ihdr.writeUInt32BE(size, 4)
  ihdr[8] = 8 // bit depth
  ihdr[9] = 2 // RGB, no alpha: iOS fills transparent pixels with black
  const raw = Buffer.alloc((size * 3 + 1) * size)
  for (let y = 0; y < size; y++) {
    raw[y * (size * 3 + 1)] = 0 // filter: none
    rgb.copy(raw, y * (size * 3 + 1) + 1, y * size * 3, (y + 1) * size * 3)
  }
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ])
}

// ---------- ink ----------

// Solarized Osaka: base02 sheet, base1 lyric lines, cyan spine, yellow300
// highlight and cyan300 note, on a base04 background.
const PAGE_INK = [0x07, 0x35, 0x41] // base02
const LYRIC_INK = [0xad, 0xb8, 0xb8] // base1
const EDGE_INK = [0x2a, 0xa2, 0x98] // cyan: the spine every lyric card wears
const HIGHLIGHT_INK = [0xff, 0xbf, 0x00] // yellow300: the line being read
const ACCENT_INK = [0x2b, 0xee, 0xde] // cyan300: the ♫ note

const lerp = (a, b, t) => a + (b - a) * t
const clampByte = (value) => Math.max(0, Math.min(255, Math.round(value)))

/** Background: base04, lifted toward base03 behind the mark so it is not flat. */
function background(x, y, size) {
  const u = x / size
  const v = y / size
  const glow = Math.max(0, 1 - Math.hypot(u - 0.5, v - 0.5) * 1.35) ** 2
  return [glow * 8, 0x14 + glow * 16, 0x1a + glow * 22]
}

/**
 * Places artwork drawn in a 0..1 art square onto the icon. `scale` < 1 keeps
 * the whole mark inside the maskable safe zone; the offset re-centers it.
 */
function view(scale) {
  const offset = (1 - scale) / 2
  return {
    toArt: (X, Y) => [(X - offset) / scale, (Y - offset) / scale],
    toCanvas: (x, y) => [offset + scale * x, offset + scale * y],
  }
}

// ---------- shapes ----------

function distanceToSegment(px, py, x1, y1, x2, y2) {
  const dx = x2 - x1
  const dy = y2 - y1
  const lengthSquared = dx * dx + dy * dy
  const t = lengthSquared === 0 ? 0 : Math.max(0, Math.min(1, ((px - x1) * dx + (py - y1) * dy) / lengthSquared))
  return Math.hypot(px - (x1 + dx * t), py - (y1 + dy * t))
}

function contains(shape, x, y) {
  if (shape.type === 'round') {
    if (x < shape.x0 || x > shape.x1 || y < shape.y0 || y > shape.y1) return false
    const r = Math.min(shape.r, (shape.x1 - shape.x0) / 2, (shape.y1 - shape.y0) / 2)
    const cx = Math.min(Math.max(x, shape.x0 + r), shape.x1 - r)
    const cy = Math.min(Math.max(y, shape.y0 + r), shape.y1 - r)
    return Math.hypot(x - cx, y - cy) <= r
  }
  if (shape.type === 'ellipse') {
    const cos = Math.cos(shape.angle)
    const sin = Math.sin(shape.angle)
    const px = x - shape.cx
    const py = y - shape.cy
    const rx = px * cos - py * sin
    const ry = px * sin + py * cos
    return (rx * rx) / (shape.rx * shape.rx) + (ry * ry) / (shape.ry * shape.ry) <= 1
  }
  return distanceToSegment(x, y, shape.a[0], shape.a[1], shape.b[0], shape.b[1]) <= shape.pad
}

function bboxOf(shape) {
  if (shape.type === 'round') return [shape.x0, shape.y0, shape.x1, shape.y1]
  if (shape.type === 'ellipse') {
    const reach = Math.max(shape.rx, shape.ry)
    return [shape.cx - reach, shape.cy - reach, shape.cx + reach, shape.cy + reach]
  }
  return [
    Math.min(shape.a[0], shape.b[0]) - shape.pad,
    Math.min(shape.a[1], shape.b[1]) - shape.pad,
    Math.max(shape.a[0], shape.b[0]) + shape.pad,
    Math.max(shape.a[1], shape.b[1]) + shape.pad,
  ]
}

/** Stamps every shape into a supersampled coverage buffer (1 = ink). */
function paint(shapes, coverage, stride, art) {
  for (const shape of shapes) {
    const [x0, y0, x1, y1] = bboxOf(shape)
    const [cx0, cy0] = art.toCanvas(x0, y0)
    const [cx1, cy1] = art.toCanvas(x1, y1)
    const yStart = Math.max(0, Math.floor(cy0 * stride))
    const yEnd = Math.min(stride, Math.ceil(cy1 * stride) + 1)
    const xStart = Math.max(0, Math.floor(cx0 * stride))
    const xEnd = Math.min(stride, Math.ceil(cx1 * stride) + 1)
    for (let y = yStart; y < yEnd; y++) {
      for (let x = xStart; x < xEnd; x++) {
        const [ax, ay] = art.toArt((x + 0.5) / stride, (y + 0.5) / stride)
        if (contains(shape, ax, ay)) coverage[y * stride + x] = 1
      }
    }
  }
}

// ---------- the ♫ note ----------

// Geometry in a 0..1 note square, measured from the mark's own bounding box.
const NOTE_BOX = { x: 0.175, y: 0.1325, w: 0.633, h: 0.7325 }
const HEADS = [
  { cx: 0.315, cy: 0.745, rx: 0.125, ry: 0.098, angle: -0.32, stemX: 0.437 },
  { cx: 0.655, cy: 0.678, rx: 0.125, ry: 0.098, angle: -0.32, stemX: 0.777 },
]
const STEM_TOP = [0.255, 0.19]
const STEM_HALF = 0.031
const BEAM_HALF = 0.05

/** The beamed note, fitted to a box: `top` is its highest ink, `height` its size. */
function noteShapes(top, height) {
  const scale = height / NOTE_BOX.h
  const origin = [0.5 - (NOTE_BOX.w * scale) / 2 - NOTE_BOX.x * scale, top - NOTE_BOX.y * scale]
  const nx = (u) => origin[0] + scale * u
  const ny = (v) => origin[1] + scale * v
  const shapes = []
  HEADS.forEach((head, i) => {
    shapes.push({
      type: 'ellipse',
      cx: nx(head.cx),
      cy: ny(head.cy),
      rx: scale * head.rx,
      ry: scale * head.ry,
      angle: head.angle,
    })
    shapes.push({ type: 'seg', a: [nx(head.stemX), ny(head.cy)], b: [nx(head.stemX), ny(STEM_TOP[i])], pad: scale * STEM_HALF })
  })
  // Beam joining both stems.
  shapes.push({
    type: 'seg',
    a: [nx(HEADS[0].stemX), ny(STEM_TOP[0])],
    b: [nx(HEADS[1].stemX), ny(STEM_TOP[1])],
    pad: scale * BEAM_HALF,
  })
  return shapes
}

// ---------- the lyric sheet ----------

const PAGE = { x0: 0.16, y0: 0.475, x1: 0.84, y1: 0.875, r: 0.075 }
const LYRIC = { left: 0.265, height: 0.052, radius: 0.026, gap: 0.05, widths: [0.44, 0.53, 0.32] }
const HIGHLIGHTED = 1 // the middle line reads as the match being read

// The cyan spine sits inside the sheet on its left edge, the way the accent
// band hugs the lyric cards in the list.
function spineShapes() {
  return [{
    type: 'round',
    x0: PAGE.x0 + 0.028,
    y0: PAGE.y0 + 0.045,
    x1: PAGE.x0 + 0.028 + 0.05,
    y1: PAGE.y1 - 0.045,
    r: 0.025,
  }]
}

function pageShapes() {
  return [{ type: 'round', ...PAGE }]
}

function lyricShapes() {
  const shapes = []
  const stack = LYRIC.widths.length * LYRIC.height + (LYRIC.widths.length - 1) * LYRIC.gap
  let top = PAGE.y0 + (PAGE.y1 - PAGE.y0 - stack) / 2
  LYRIC.widths.forEach((width) => {
    shapes.push({
      type: 'round',
      x0: LYRIC.left,
      y0: top,
      x1: LYRIC.left + width,
      y1: top + LYRIC.height,
      r: LYRIC.radius,
    })
    top += LYRIC.height + LYRIC.gap
  })
  return shapes
}

// ---------- compositing ----------

function drawIcon(size, contentScale) {
  const supersample = size >= 512 ? 3 : 4
  const stride = size * supersample
  const art = view(contentScale)
  const samples = supersample * supersample

  // Painted in order, so the highlighted line sits over the plain ones.
  const lineShapes = lyricShapes()
  const layers = [
    { ink: PAGE_INK, shapes: pageShapes() },
    { ink: EDGE_INK, shapes: spineShapes() },
    {
      ink: LYRIC_INK,
      shapes: lineShapes.filter((_, index) => index !== HIGHLIGHTED),
    },
    { ink: HIGHLIGHT_INK, shapes: [lineShapes[HIGHLIGHTED]] },
    { ink: ACCENT_INK, shapes: noteShapes(0.065, 0.36) },
  ]
  for (const layer of layers) {
    layer.coverage = new Uint8Array(stride * stride)
    paint(layer.shapes, layer.coverage, stride, art)
  }

  const rgb = Buffer.alloc(size * size * 3)
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let out = background(x, y, size)
      for (const layer of layers) {
        let covered = 0
        for (let sy = 0; sy < supersample; sy++) {
          for (let sx = 0; sx < supersample; sx++) {
            covered += layer.coverage[(y * supersample + sy) * stride + (x * supersample + sx)]
          }
        }
        const alpha = covered / samples
        if (alpha === 0) continue
        // Clamp before writing: Buffer truncates modulo 256 and would flip the
        // bright ink into a dark, wrong hue.
        out = [
          clampByte(lerp(out[0], layer.ink[0], alpha)),
          clampByte(lerp(out[1], layer.ink[1], alpha)),
          clampByte(lerp(out[2], layer.ink[2], alpha)),
        ]
      }
      const at = (y * size + x) * 3
      rgb[at] = out[0]
      rgb[at + 1] = out[1]
      rgb[at + 2] = out[2]
    }
  }
  return rgb
}


const size = 1024
const out = resolve(root, 'Notas/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png')
mkdirSync(dirname(out), { recursive: true })
writeFileSync(out, png(size, drawIcon(size, 1)))
console.log(`wrote ${out} (${size}x${size})`)
