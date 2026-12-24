const test = require('node:test')
const assert = require('node:assert/strict')
const { decodeGuidance, arrow, distance, distanceParts, distanceFontSize, nextDistanceFontSize, clock, remainingTime,
  nextTurn, marqueeOffset } = require('../src/common/guidance')

test('accepts each v1 state and preserves zero distances and sequence', () => {
  for (const s of ['g', 'r', 'a', 'i']) {
    const frame = { v: 1, seq: 65535, s, m: 6, d: 0, r: 'テスト通り', rt: 0, rd: 0, eta: '00:00' }
    assert.deepEqual(decodeGuidance(JSON.stringify(frame)), frame)
    for (const patch of [{ v: 2 }, { seq: 65536 }, { m: -1 }, { d: 1.5 }, { eta: '24:00' }]) {
      assert.equal(decodeGuidance(JSON.stringify({ ...frame, ...patch })), null)
    }
  }
  assert.equal(decodeGuidance('{'), null)
})

test('formats distances and the band clock', () => {
  assert.equal(distance(0), '0m')
  assert.equal(distance(999), '999m')
  assert.equal(distance(1200), '1.2km')
  assert.equal(distance(9949), '9.9km')
  assert.equal(distance(65500), '66km')  // 10km 以上は整数
  assert.deepEqual(distanceParts(128300), { value: '128', unit: 'km' })
  assert.equal(nextDistanceFontSize('500m'), 30)
  assert.equal(nextDistanceFontSize('66km'), 30)
  assert.ok(nextDistanceFontSize('1234km') < 30)  // 入らないときだけ小さく
  assert.equal(clock(new Date(2026, 11, 21, 0, 5)), '00:05')
  assert.deepEqual(distanceParts(1200), { value: '1.2', unit: 'km' })
  assert.equal(distanceFontSize('350', 'm'), 78)
  assert.equal(distanceFontSize('1.2', 'km'), 78)
  assert.ok(distanceFontSize('120.9', 'km') < 78)
})

test('formats remaining time and preserves the optional v1 fields', () => {
  assert.equal(remainingTime(39 * 60), '39min')
  assert.equal(remainingTime(59 * 60 + 59), '59min')
  assert.equal(remainingTime(60 * 60), '1h00m')
  assert.equal(remainingTime(95 * 60), '1h35m')
  const frame = { v: 1, seq: 1, s: 'g', m: 6, d: 50, r: '', rt: 0, rd: 50, eta: '00:00' }
  assert.equal(nextTurn(frame), null)
  assert.equal(nextTurn({ ...frame, nm: 0 }), null)
  assert.equal(nextTurn({ ...frame, nm: 7, nd: -1 }), null)
  const optional = { ...frame, nm: 0, nd: 0, p: 0 }
  assert.deepEqual(decodeGuidance(JSON.stringify(optional)), optional)
  assert.equal(nextTurn(optional).distance, '0m')
  assert.equal(nextTurn({ ...optional, s: 'r' }), null)
})

test('scrolls overflowing text after one second and leaves a 60px gap', () => {
  assert.equal(marqueeOffset(3000, 186), 0)
  assert.equal(marqueeOffset(999, 240), 0)
  assert.equal(marqueeOffset(2000, 240), 60)
  assert.equal(marqueeOffset(5000, 240), 240)
  assert.equal(marqueeOffset(5999, 240), 299)
  assert.equal(marqueeOffset(6000, 240), 0)
})

test('Google turns choose an existing asset for every byte', () => {
  const fs = require('node:fs')
  const path = require('node:path')
  assert.equal(arrow(6), 'left')
  assert.equal(arrow(7), 'right')
  assert.equal(arrow(5), 'straight')
  assert.equal(arrow(3), 'flag')
  assert.equal(arrow(43), 'round-right')
  assert.equal(arrow(44), 'round-left')
  assert.equal(arrow(63), 'straight')
  for (let m = 0; m <= 255; m++) {
    assert.ok(fs.existsSync(path.join(__dirname, '../src/common', arrow(m) + '.png')))
  }
})
