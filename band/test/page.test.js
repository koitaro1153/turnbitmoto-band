const test = require('node:test')
const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { join } = require('node:path')
const { runInNewContext } = require('node:vm')
const guidance = require('../src/common/guidance')

function createPage(setScreen = ({ success }) => success()) {
  const source = readFileSync(join(__dirname, '../src/pages/index/index.ux'), 'utf8')
  const script = source.match(/<script>([\s\S]+?)<\/script>/)[1]
    .replace(/^import .+$/gm, '')
    .replace('export default', 'page =')
  const replies = []
  const ticks = []
  const screen = []
  const saved = []
  const connection = {
    getReadyState({ success }) { success({ status: 1 }) },
    send({ data }) { replies.push(data) }
  }
  const context = {
    require: () => guidance,
    interconnect: { instance: () => connection },
    brightness: { setKeepScreenOn(options) {
      screen.push(options.keepScreenOn)
      setScreen(options)
    } },
    storage: {
      get({ success }) { success('left') },
      set(options) { saved.push(options) }
    },
    setInterval: () => 1,
    clearInterval: () => {}
  }
  runInNewContext(script, context)
  const page = Object.assign({}, context.page, context.page.private, {
    $nextTick: callback => ticks.push(callback),
    $element: () => ({ getBoundingClientRect: ({ success }) => success({ width: 300 }) })
  })

  page.onInit()
  page.onShow()
  page.onReady()
  return { page, connection, replies, ticks, screen, saved }
}

test('page applies guidance, ACKs after the view update, and releases the screen', () => {
  const { page, connection, replies, ticks, screen } = createPage()
  const acks = () => replies.map(result => result.ack)
  const send = (s, seq) => connection.onmessage({
    data: JSON.stringify({ v: 1, seq, s, m: 7, d: 1200, r: 'テスト通り', rt: 300, rd: 5000, eta: '12:46' })
  })
  send('g', 1)
  assert.equal(page.icon, guidance.icon(7, false))
  assert.equal(page.headline, '1.2')
  assert.equal(page.unit, 'km')
  assert.equal(page.road, 'テスト通り')
  assert.equal(page.eta, '12:46')
  assert.equal(page.remainingDistance, '5km')
  assert.equal(page.nextIcon, '')
  assert.equal(page.showProgress, false)
  assert.deepEqual(acks(), [])
  ticks.shift()()
  ticks.shift()()
  assert.deepEqual(acks(), [1])
  send('r', 2)
  assert.equal(page.headline, '再検索中')
  send('a', 3)
  assert.equal(page.icon, '/common/flag.png')
  assert.equal(page.headline, '到着')
  send('i', 4)
  assert.equal(page.state, 'i')
  assert.deepEqual(screen, [true, false])
  send('g', 5)
  connection.onclose()
  assert.equal(page.state, 'i')
  assert.deepEqual(screen, [true, false, true, false])
  page.onDestroy()
  assert.equal(connection.onmessage, null)
})

test('numbered probes have their own view and return the band timestamp', () => {
  const { page, connection, replies, ticks } = createPage()
  for (const probe of [65536, 65538, -1, '65539']) {
    connection.onmessage({ data: JSON.stringify({ v: 1, probe }) })
  }
  assert.equal(page.probeVisible, true)
  assert.equal(page.probeNumber, '#65538')
  assert.equal(page.probeCount, 2)
  assert.deepEqual(replies, [])
  for (const tick of ticks) tick()
  assert.deepEqual(replies.map(result => result.ack), [65536, 65538])
  assert.ok(replies.every(result => Number.isSafeInteger(result.t) && result.t > 0))
  connection.onmessage({ data: '{"v":1,"seq":6,"s":"g","m":7,"d":350,"r":"試験案内","rt":300,"rd":2400,"eta":"12:46"}' })
  assert.equal(page.probeVisible, false)
  assert.equal(page.headline, '350')
  connection.onclose()
  assert.equal(page.probeCount, 0)
})

test('next turn raises the arrow, progress shows at zero and unchanged text keeps scrolling', () => {
  const { page, ticks } = createPage()
  const send = patch => page.receive(JSON.stringify({
    v: 1, seq: 1, s: 'g', m: 6, d: 50, r: '長い道の名前', rt: 2340, rd: 20000, eta: '20:42', ...patch
  }))
  send({ nm: 7, nd: 500, p: 0 })
  assert.equal(page.nextIcon, guidance.icon(7, true))
  assert.equal(page.nextDistance, '500m')
  assert.equal(page.showProgress, true)
  assert.equal(page.progressWidth, 0)
  ticks.shift()()
  assert.equal(page.roadScroll, true)
  assert.equal(page.roadRepeat, 360)
  const generation = page.roadGeneration
  send({ nm: 7, nd: 450, p: 350 })
  assert.equal(page.progressWidth, 98)
  assert.equal(page.roadGeneration, generation)
  send({ nm: 7, p: 1001 })
  assert.equal(page.nextIcon, '')
  assert.equal(page.showProgress, false)
  page.onHide()
  assert.equal(page.roadScroll, false)
})

test('restores the orientation and writes the latest long-press choice in order', () => {
  const { page, saved } = createPage()
  assert.equal(page.reverse, true)
  page.toggleOrientation()
  assert.equal(page.reverse, false)
  assert.equal(saved[0].value, 'right')
  page.toggleOrientation()
  assert.equal(saved.length, 1)
  saved[0].complete()
  assert.equal(saved[1].value, 'left')
  page.receive('{"v":1,"probe":1}')
  page.toggleOrientation()
  assert.equal(page.reverse, true)
})

test('keep requests report API results and closing the link releases the screen', () => {
  const calls = []
  const { page, connection, replies, ticks, screen } = createPage(options => calls.push(options))
  const keep = value => connection.onmessage({ data: JSON.stringify({ v: 1, keep: value }) })
  keep(true)
  assert.equal(page.probeStatus, '点灯確認中')
  calls.shift().success()
  ticks.shift()()
  assert.equal(page.probeStatus, '点灯 OK')
  assert.equal(replies[0].keep, true)
  assert.equal(replies[0].ok, true)
  keep(false)
  calls.shift().fail('device-specific API message', 123)
  ticks.shift()()
  assert.equal(page.probeStatus, '解除 NG')
  assert.equal(replies[1].ok, false)
  assert.equal(replies[1].err, 'setKeepScreenOn')
  keep(true)
  calls.shift().success()
  ticks.shift()()
  connection.onclose()
  assert.deepEqual(screen, [true, false, true, false])
  assert.equal(page.probeVisible, false)
})
