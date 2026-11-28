(function (root) {
  "use strict";

  function seedFrom(str) {
    var h = 1779033703 ^ str.length;
    for (var i = 0; i < str.length; i++) {
      h = Math.imul(h ^ str.charCodeAt(i), 3432918353);
      h = (h << 13) | (h >>> 19);
    }
    h = Math.imul(h ^ (h >>> 16), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    return (h ^= h >>> 16) >>> 0;
  }

  function rng(str) {
    var a = seedFrom(str);
    return function () {
      a = (a + 0x6d2b79f5) | 0;
      var t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function fits(cards, hand, c) {
    for (var i = 0; i < hand.length; i++) {
      var h = cards[hand[i]];
      if (h.fam === c.fam) return false;
      if (c.style && h.style === c.style) return false;
    }
    return true;
  }

  function hands(cards, seed, size) {
    size = size || 6;
    var next = rng("deck:" + seed);
    var order = [];
    for (var i = 0; i < cards.length; i++) order.push(i);
    for (var j = order.length - 1; j > 0; j--) {
      var k = Math.floor(next() * (j + 1));
      var t = order[j]; order[j] = order[k]; order[k] = t;
    }
    var left = order.slice();
    var out = [];
    while (left.length) {
      var hand = [];
      for (var n = 0; n < left.length && hand.length < size;) {
        if (fits(cards, hand, cards[left[n]])) hand.push(left.splice(n, 1)[0]);
        else n++;
      }
      for (var m = 0; m < order.length && hand.length < size; m++) {
        if (hand.indexOf(order[m]) < 0 && fits(cards, hand, cards[order[m]])) hand.push(order[m]);
      }
      if (hand.length === size) out.push(hand);
      else break;
    }
    return out;
  }

  function tilts(seed, hand, count) {
    var next = rng("tilt:" + seed + ":" + hand);
    var out = [];
    for (var i = 0; i < count; i++) {
      var sign = i % 2 ? 1 : -1;
      out.push({ r: +(sign * (0.6 + next() * 1.6)).toFixed(2), y: Math.round(next() * 8 - 4) });
    }
    return out;
  }

  function newSeed() {
    var abc = "abcdefghjkmnpqrstuvwxyz23456789", s = "";
    for (var i = 0; i < 4; i++) s += abc[Math.floor(Math.random() * abc.length)];
    return s;
  }

  var api = { hands: hands, tilts: tilts, newSeed: newSeed, rng: rng };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.ManekiDeal = api;
})(typeof window !== "undefined" ? window : this);
