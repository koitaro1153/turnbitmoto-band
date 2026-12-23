const test = require('node:test')
const assert = require('node:assert/strict')
const { decodeGuidance, arrow, distance, clock } = require('../src/common/guidance')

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
  assert.equal(clock(new Date(2026, 11, 21, 0, 5)), '00:05')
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
