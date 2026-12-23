function integer(value, max) {
  return Number.isInteger(value) && value >= 0 && value <= max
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

function distance(meters) {
  return meters < 1000 ? meters + 'm' : (meters / 1000).toFixed(1) + 'km'
}

function twoDigits(value) { return ('0' + value).slice(-2) }
function clock(now) { return twoDigits(now.getHours()) + ':' + twoDigits(now.getMinutes()) }

module.exports = { decodeGuidance, arrow, distance, clock }
