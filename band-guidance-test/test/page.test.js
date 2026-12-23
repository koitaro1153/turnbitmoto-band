const test = require('node:test')
const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { join } = require('node:path')
const { runInNewContext } = require('node:vm')

const source = path => readFileSync(join(__dirname, '../src', path), 'utf8')
const script = source('pages/index/index.ux').split('<script>')[1].split('</script>')[0]
  .replace('export default', 'page =')

function fixture({ converted = true, errors = false } = {}) {
  const module = { exports: {} }
  runInNewContext(source('common/guidance.js'), { module, require() {
    if (!converted) throw new Error('missing map')
    return [0, 1, 2, 3, 4, 5, 6, 7]
  } })
  const calls = []
  const replies = []
  const ticks = []
  const connection = {
    getReadyState({ success }) { success({ status: 1 }) },
    send({ data, success }) { replies.push(data); success() }
  }
  const features = {
    storage: {
      get({ success }) {
        calls.push('read')
        if (errors) throw new Error('storage unavailable')
        success('left')
      },
      set({ value, success }) { calls.push('write ' + value); success() }
    },
    interconnect: { instance() {
      calls.push('connect')
      if (errors) throw new Error('interconnect unavailable')
      return connection
    } },
    brightness: { setKeepScreenOn({ keepScreenOn, success, fail }) {
      calls.push(keepScreenOn)
      if (errors) fail('brightness unavailable', 123)
      else success()
    } }
  }
  const context = {
    require: name => name.startsWith('@system.') ? features[name.slice(8)] : module.exports,
    console: { info() {} },
    setTimeout: () => 1, clearTimeout() {},
    setInterval() { calls.push('scroll'); return 1 }, clearInterval() {}
  }
  runInNewContext(script, context)
  const page = Object.assign({}, context.page, context.page.private, {
    $nextTick: callback => ticks.push(callback),
    $element: () => ({ getBoundingClientRect: ({ success }) => success({ width: 350 }) }),
    $app: { exit() { calls.push('exit') } }
  })
  page.onInit()
  page.onShow()
  return { calls, replies, ticks, connection, page }
}

test('stages add only their own features and acknowledge a sample after drawing', () => {
  const { calls, replies, ticks, connection, page } = fixture()
  assert.match(page.result, /^段 0:.*OK/)
  assert.deepEqual(calls, [])
  page.advance()
  assert.equal(page.icon, '/common/left.png')
  assert.deepEqual(calls, [])
  page.advance()
  assert.equal(page.reverse, true)
  assert.deepEqual(calls, ['read', 'write left'])
  page.advance()
  assert.equal(page.icon, '/common/maneuver/large-6.png')
  assert.equal(page.nextIcon, '/common/maneuver/small-7.png')
  assert.deepEqual(calls, ['read', 'write left'])
  page.advance()
  ticks.shift()()
  assert.equal(page.roadScroll, true)
  assert.deepEqual(calls, ['read', 'write left', 'scroll'])
  page.advance()
  assert.deepEqual(calls, ['read', 'write left', 'scroll', 'connect'])
  connection.onmessage({ data: '{"v":1,"seq":8,"s":"r","m":0,"d":0,"r":"","rt":0,"rd":0,"eta":"12:46"}' })
  assert.equal(page.headline, '再検索中')
  assert.equal(replies.length, 0)
  ticks.shift()()
  assert.equal(replies[0].ack, 8)
  page.advance()
  assert.equal(calls.at(-1), true)
  page.advance()
  assert.equal(calls.at(-1), false)
  page.advance()
  assert.equal(page.stage, 0)
  assert.equal(connection.onmessage, null)
  page.advance()
  assert.equal(page.icon, '/common/left.png')
  assert.deepEqual(calls.slice(-2), [true, false])
})

test('missing assets and API errors leave tap and long press available at every stage', () => {
  for (let last = 0; last <= 7; last++) {
    const { page, calls, ticks } = fixture({ converted: false, errors: true })
    for (let stage = 1; stage <= last; stage++) {
      page.advance()
      while (ticks.length) ticks.shift()()
      assert.match(page.result, new RegExp('^段 ' + stage + ':'))
      if ([2, 5, 6, 7].includes(stage)) {
        assert.match(page.result, /エラー/)
        assert.match(page.resultDetail, /unavailable/)
      }
      if (stage === 3) {
        assert.match(page.result, /なし/)
        assert.equal(page.icon, '/common/left.png')
      }
    }
    page.exitApp()
    page.advance()
    assert.equal(page.stage, last)
    assert.equal(calls.at(-1), 'exit')
    if (last >= 6) assert.equal(calls.at(-2), false)
  }
})
