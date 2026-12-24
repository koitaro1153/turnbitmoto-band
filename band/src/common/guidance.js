function integer(value, max) {
  return Number.isInteger(value) && value >= 0 && value <= max
}

let maneuverMap
try {
  maneuverMap = require('./maneuver/map.json')
} catch (_) {
  // The public package ships the original, locally drawn arrows.
}

function decodeGuidance(raw) {
  var frame
  try { frame = JSON.parse(raw) } catch (_) { return null }
  if (!frame || frame.v !== 1 || ['g', 'r', 'a', 'i'].indexOf(frame.s) < 0 ||
      !integer(frame.seq, 65535) || !integer(frame.m, 255) ||
      !integer(frame.d, 4294967295) || !integer(frame.rt, 4294967295) ||
      !integer(frame.rd, 4294967295) || typeof frame.r !== 'string' ||
      typeof frame.eta !== 'string' || !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(frame.eta)) {
    return null
  }
  return frame
}

function arrow(maneuver) {
  // NavigationFrame.googleManeuver uses the same numbering as Display.
  if ([2, 3, 4].indexOf(maneuver) >= 0) return 'flag'
  if ([6, 12, 22, 28, 39].indexOf(maneuver) >= 0) return 'left'
  if ([7, 13, 23, 29, 40].indexOf(maneuver) >= 0) return 'right'
  if ([8, 10, 17, 19, 24, 26, 32, 35, 37].indexOf(maneuver) >= 0) return 'slight-left'
  if ([9, 11, 18, 20, 25, 27, 33, 36, 38].indexOf(maneuver) >= 0) return 'slight-right'
  if ([14, 30, 41].indexOf(maneuver) >= 0) return 'uturn-right'
  if ([15, 31, 42].indexOf(maneuver) >= 0) return 'uturn-left'
  if (maneuver >= 43 && maneuver <= 62) return maneuver % 2 === 0 ? 'round-left' : 'round-right'
  return 'straight'
}

function icon(maneuver, small) {
  const index = maneuverMap && maneuverMap[maneuver]
  if (Number.isInteger(index)) {
    return '/common/maneuver/' + (small ? 'small-' : 'large-') + index + '.png'
  }
  return '/common/' + arrow(maneuver) + '.png'
}

function distanceParts(meters) {
  // 10km 以上は小数をなくす（走りながら見るのに 0.1km は要らない。欄からはみ出さないように）
  if (meters < 1000) return { value: String(meters), unit: 'm' }
  if (meters < 10000) return { value: (meters / 1000).toFixed(1), unit: 'km' }
  return { value: String(Math.round(meters / 1000)), unit: 'km' }
}

function distance(meters) {
  const { value, unit } = distanceParts(meters)
  return value + unit
}

function distanceFontSize(value, unit) {
  // Reserve room for the unit and the gap before fitting the digits.
  const digitWidths = value.length * 0.64 - (value.indexOf('.') >= 0 ? 0.32 : 0)
  return Math.min(78, Math.floor((188 - (unit === 'm' ? 38 : 61)) / digitWidths))
}

// 次の案内の距離（幅 100px の欄、ふだん 30px）。収まらないときだけ小さくする。
const NEXT_DISTANCE_WIDTH = 98
function nextDistanceFontSize(text) {
  let em = 0
  for (const ch of text) em += ch === '.' ? 0.3 : ch === 'k' ? 0.56 : ch === 'm' ? 0.88 : 0.6
  return Math.max(16, Math.min(30, Math.floor(NEXT_DISTANCE_WIDTH / em)))
}

function twoDigits(value) { return ('0' + value).slice(-2) }
function clock(now) { return twoDigits(now.getHours()) + ':' + twoDigits(now.getMinutes()) }

function remainingTime(seconds) {
  const minutes = Math.ceil(seconds / 60)
  return seconds < 3600 ? Math.min(minutes, 59) + 'min' :
    Math.floor(minutes / 60) + 'h' + twoDigits(minutes % 60) + 'm'
}

function nextTurn(frame) {
  if (frame.s !== 'g' || !integer(frame.nm, 255) || !integer(frame.nd, 4294967295)) return null
  return { icon: icon(frame.nm, true), distance: distance(frame.nd) }
}

const ROAD_WIDTH = 186

function marqueeOffset(elapsed, textWidth) {
  if (textWidth <= ROAD_WIDTH) return 0
  const period = textWidth + 60
  const cycle = elapsed % (1000 + period / 0.06)
  return Math.floor(Math.max(0, cycle - 1000) * 0.06)
}

module.exports = { decodeGuidance, arrow, icon, distance, distanceParts, distanceFontSize, nextDistanceFontSize, clock,
  remainingTime, nextTurn, integer, ROAD_WIDTH, marqueeOffset }
