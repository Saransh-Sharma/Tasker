#!/usr/bin/env node
// Node 24. Run node export.mjs --pack after recapturing the original headers.
// To export from the packed assets, run node export.mjs <out_folder> [codes...]
import { createHash } from 'node:crypto'
import { copyFileSync, mkdirSync, readFileSync, readdirSync, realpathSync, writeFileSync } from 'node:fs'
import { join, resolve, sep } from 'node:path'
import { promisify } from 'node:util'
import { brotliCompressSync, brotliDecompressSync, constants, crc32, deflate, inflateSync } from 'node:zlib'

const compress = promisify(deflate)
const art = join(import.meta.dirname, 'art')
const packed = join(art, 'packed')
const reference = 'en-US'
const devices = { iPhone: [1320, 2868], iPad: [2064, 2752] }
const shots = ['today', 'day', 'habits', 'focus', 'journal', 'week', 'layouts', 'sidekick']
  .map((name, i) => `0${i + 1}-${name}.png`)
const signature = Buffer.from('89504e470d0a1a0a', 'hex')

function check(ok, message) {
  if (!ok) throw new Error(message)
}

function packedName(code, file) {
  return code === reference ? file : file.replace(/\.png$/, '.br')
}

function verifySet(dir, code = reference) {
  const files = readdirSync(dir).filter(name => /\.(png|br)$/i.test(name)).sort()
  const expected = shots.map(file => packedName(code, file))
  check(files.join() === expected.join(), `${dir} must have exactly the eight numbered screenshots`)
}

// Accept noninterlaced 8-bit RGB captures, with no transparency or color conversion.
function readCapture(path, width, fullHeight) {
  const png = readFileSync(path)
  const valid = (ok, reason) => check(ok, `${path}: ${reason}`)
  valid(png.subarray(0, 8).equals(signature), 'invalid PNG signature')
  const parts = []
  let header, ended = false
  for (let p = 8; p < png.length;) {
    valid(p + 12 <= png.length, 'truncated chunk')
    const end = p + 8 + png.readUInt32BE(p)
    const type = png.toString('latin1', p + 4, p + 8)
    valid(end + 4 <= png.length, `truncated ${type}`)
    valid(crc32(png.subarray(p + 4, end)) === png.readUInt32BE(end), `bad ${type} CRC`)
    const data = png.subarray(p + 8, end)
    if (type === 'IHDR') {
      valid(p === 8 && data.length === 13, 'invalid IHDR')
      valid(data.subarray(8).equals(Buffer.from([8, 2, 0, 0, 0])), 'expected 8-bit RGB')
      valid(data.readUInt32BE(0) === width, 'wrong width')
      header = Buffer.from(data)
    } else if (type === 'IDAT') {
      valid(header, 'IDAT before IHDR')
      parts.push(data)
    } else if (type === 'IEND') {
      valid(data.length === 0 && end + 4 === png.length, 'invalid IEND')
      ended = true
    } else {
      valid(header && !parts.length && ['sRGB', 'pHYs'].includes(type), `unexpected ${type}`)
    }
    p = end + 4
  }
  valid(ended && header && parts.length, 'incomplete PNG')
  const height = header.readUInt32BE(4)
  valid(height > 0 && height < fullHeight, 'invalid height')
  const stride = width * 3 + 1
  const payload = Buffer.concat(parts)
  const { buffer: rows, engine } = inflateSync(payload, { maxOutputLength: stride * height, info: true })
  valid(engine.bytesWritten === payload.length && rows.length === stride * height, 'invalid image data length')
  for (let p = 0; p < rows.length; p += stride) valid(rows[p] <= 4, 'invalid row filter')
  return { header, height, rows }
}

// Chromium can choose different PNG predictors for two almost identical rows.
// Compute the five possible filters of the reference once per device and shot.
function referenceFilters(base, stride) {
  const filters = Array.from({ length: 5 }, () => Buffer.alloc(base.rows.length))
  const pixels = filters[0]
  for (let start = 0; start < base.rows.length; start += stride) {
    const filter = base.rows[start]
    for (let i = start + 1; i < start + stride; i++) {
      const left = i > start + 3 ? pixels[i - 3] : 0
      const above = start ? pixels[i - stride] : 0
      const corner = start && i > start + 3 ? pixels[i - stride - 3] : 0
      const p = left + above - corner
      const a = Math.abs(p - left), b = Math.abs(p - above), c = Math.abs(p - corner)
      const paeth = a <= b && a <= c ? left : b <= c ? above : corner
      const average = (left + above) >> 1
      const predictor = filter === 0 ? 0 : filter === 1 ? left : filter === 2 ? above : filter === 3 ? average : paeth
      const value = (base.rows[i] + predictor) & 255
      pixels[i] = value
      filters[1][i] = value - left
      filters[2][i] = value - above
      filters[3][i] = value - average
      filters[4][i] = value - paeth
    }
  }
  return filters
}

// Each .br contains a 32-byte SHA-256 followed by the localized filter byte
// and RGB residuals modulo 256 for each row. No original header is needed.
function applyReference(rows, base, direction) {
  const stride = base.rows.length / base.height
  base.filters ??= referenceFilters(base, stride)
  for (let start = 0; start < rows.length; start += stride) {
    const filtered = base.filters[rows[start]]
    check(filtered, 'Invalid filter in localized header')
    for (let i = start + 1; i < start + stride; i++) rows[i] += direction * filtered[i]
  }
}

function digest(header, rows) {
  return createHash('sha256').update(header).update(rows).digest()
}

function readPackedHeader(path, base) {
  const size = base.rows.length + 32
  const data = brotliDecompressSync(readFileSync(path), { maxOutputLength: size })
  check(data.length === size, `${path}: invalid packed size`)
  const rows = data.subarray(32)
  applyReference(rows, base, 1)
  check(digest(base.header, rows).equals(data.subarray(0, 32)), `${path}: header SHA-256 mismatch`)
  return { header: base.header, height: base.height, rows }
}

function packHeaders(codes) {
  const originals = join(art, 'headers')
  let count = 0
  for (const [device, [width, height]] of Object.entries(devices)) {
    for (const code of codes) {
      verifySet(join(originals, code, device))
      mkdirSync(join(packed, code, device), { recursive: true })
    }
    for (const file of shots) {
      const source = join(originals, reference, device, file)
      const target = join(packed, reference, device, file)
      copyFileSync(source, target)
      const base = readCapture(target, width, height)
      const body = readCapture(join(art, 'bodies', device, file), width, height)
      check(base.height + body.height === height, `${target}: unexpected height`)
      for (const code of codes) {
        const original = readCapture(join(originals, code, device, file), width, height)
        check(original.header.equals(base.header), `${code}/${device}/${file}: incompatible IHDR`)
        const path = join(packed, code, device, packedName(code, file))
        if (code !== reference) {
          const delta = Buffer.concat([digest(original.header, original.rows), original.rows])
          applyReference(delta.subarray(32), base, -1)
          writeFileSync(path, brotliCompressSync(delta, { params: { [constants.BROTLI_PARAM_QUALITY]: 5 } }))
        }
        const decoded = code === reference ? base : readPackedHeader(path, base)
        check(decoded.rows.equals(original.rows), `${path}: filtered rows changed`)
        count++
      }
    }
    for (const code of codes) verifySet(join(packed, code, device), code)
  }
  console.log(`Packed and verified ${count} headers across ${codes.length} locales`)
}

function detachFirstRow(rows, width) {
  // PNG assumes a zero row above row 0. After a join the row above is real.
  // Up with zero above is None. Paeth with zero above and above-left is Sub.
  if (rows[0] === 2) rows[0] = 0
  else if (rows[0] === 4) rows[0] = 1
  else if (rows[0] === 3) {
    // Average with zero above adds floor(left/2). Decode just this row to None.
    for (let x = 4; x <= width * 3; x++) rows[x] = (rows[x] + (rows[x - 3] >> 1)) & 255
    rows[0] = 0
  }
}

function chunk(type, data = Buffer.alloc(0)) {
  const out = Buffer.alloc(12 + data.length)
  out.writeUInt32BE(data.length)
  out.write(type, 4, 'ascii')
  out.set(data, 8)
  out.writeUInt32BE(crc32(out.subarray(4, -4)), out.length - 4)
  return out
}

async function exportScreens(folder, codes) {
  const out = resolve(folder)
  mkdirSync(out, { recursive: true })
  check(!(realpathSync(out) + sep).startsWith(realpathSync(art) + sep), 'Choose a separate output folder')
  const sums = new Map()
  for (const [device, [width, height]] of Object.entries(devices)) {
    const bodies = join(art, 'bodies', device)
    verifySet(bodies)
    verifySet(join(packed, reference, device))
    for (const code of codes) {
      verifySet(join(packed, code, device), code)
      mkdirSync(join(out, code, device), { recursive: true })
    }
    for (const file of shots) {
      const body = readCapture(join(bodies, file), width, height)
      const base = readCapture(join(packed, reference, device, file), width, height)
      detachFirstRow(body.rows, width)
      // Reuse the decoded device body and keep at most four deflates in flight.
      for (let i = 0; i < codes.length; i += 4) {
        await Promise.all(codes.slice(i, i + 4).map(async code => {
          const name = join(code, device, file)
          const top = code === reference ? base : readPackedHeader(join(packed, code, device, packedName(code, file)), base)
          check(top.height + body.height === height, `${name}: expected ${width}×${height}`)
          const header = Buffer.from(top.header)
          header.writeUInt32BE(height, 4)
          const image = await compress(Buffer.concat([top.rows, body.rows]), { level: 1 })
          const png = Buffer.concat([signature, chunk('IHDR', header), chunk('IDAT', image), chunk('IEND')])
          writeFileSync(join(out, name), png)
          sums.set(name, createHash('sha256').update(png).digest('hex'))
        }))
      }
    }
    for (const code of codes) verifySet(join(out, code, device))
  }
  const lines = [...sums.keys()].sort().map(name => `${sums.get(name)}  ${name}\n`)
  writeFileSync(join(out, 'SHA256SUMS'), lines.join(''))
  console.log(`Exported ${lines.length} RGB screenshots and SHA256SUMS to ${out}`)
}

try {
  const [folder, ...requested] = process.argv.slice(2)
  check(folder, 'Usage: node export.mjs --pack | <out_folder> [codes...]')
  const { locales } = JSON.parse(readFileSync(join(import.meta.dirname, 'markets.json'), 'utf8'))
  const codes = requested.length ? [...new Set(requested)] : Object.keys(locales)
  for (const code of codes) check(Object.hasOwn(locales, code), `Unknown locale: ${code}`)
  if (folder === '--pack') {
    check(!requested.length, '--pack requires all locales. Run node export.mjs --pack')
    packHeaders(codes)
  } else {
    await exportScreens(folder, codes)
  }
} catch (error) {
  console.error(error.message)
  process.exitCode = 1
}
