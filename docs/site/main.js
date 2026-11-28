(function () {
  "use strict";

  var REPO = "francosae/maneki-vfx";
  var status = document.getElementById("copy-status");

  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text).then(
        function () { return true; },
        function () { return legacyCopy(text); }
      );
    }
    return Promise.resolve(legacyCopy(text));
  }

  function legacyCopy(text) {
    var active = document.activeElement;
    var area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.setAttribute("aria-hidden", "true");
    area.className = "sr";
    document.body.appendChild(area);
    area.select();
    area.setSelectionRange(0, text.length);
    var ok = false;
    try { ok = document.execCommand("copy"); } catch (e) { ok = false; }
    document.body.removeChild(area);
    if (active && typeof active.focus === "function") active.focus({ preventScroll: true });
    return ok;
  }

  function selectText(el) {
    var range = document.createRange();
    range.selectNodeContents(el);
    var sel = window.getSelection();
    sel.removeAllRanges();
    sel.addRange(range);
  }

  function say(msg) {
    if (!status) return;
    status.textContent = "";
    window.setTimeout(function () { status.textContent = msg; }, 30);
  }

  var timers = new WeakMap();

  function showToSelect(btn, text) {
    var box = btn.parentNode.parentNode.querySelector("textarea.fallback");
    if (!box) {
      box = document.createElement("textarea");
      box.className = "fallback";
      box.readOnly = true;
      box.rows = 6;
      box.setAttribute("aria-label", "The install prompt");
      btn.parentNode.parentNode.insertBefore(box, btn.parentNode.nextSibling);
    }
    box.value = text;
    box.hidden = false;
    box.focus();
    box.select();
  }

  function onCopy(btn) {
    var source = document.getElementById(btn.getAttribute("data-copy"));
    if (!source) return;
    var text = source.textContent.replace(/^\s+|\s+$/g, "");
    var what = btn.getAttribute("data-what") || "the text";
    var confirm = document.getElementById(btn.getAttribute("data-confirm") || "");
    copyText(text).then(function (ok) {
      var label = btn.querySelector("[data-label]");
      if (!btn.hasAttribute("data-idle")) btn.setAttribute("data-idle", label ? label.textContent : "");
      clearTimeout(timers.get(btn));
      if (ok) {
        btn.setAttribute("data-state", "ok");
        if (label) label.textContent = "Copied";
        if (confirm) { confirm.hidden = false; say(confirm.textContent); }
        else say("Copied " + what + ".");
      } else {
        btn.setAttribute("data-state", "fail");
        if (label) label.textContent = "Select it";
        if (source.tagName === "SCRIPT") showToSelect(btn, text); else selectText(source);
        say("Could not copy. The text is selected: press Command C or Control C.");
      }
      timers.set(btn, window.setTimeout(function () {
        btn.removeAttribute("data-state");
        if (label) label.textContent = btn.getAttribute("data-idle");
        if (confirm) confirm.hidden = true;
      }, confirm ? 6000 : 2200));
    });
  }

  document.addEventListener("click", function (ev) {
    var btn = ev.target.closest ? ev.target.closest("button[data-copy]") : null;
    if (btn) onCopy(btn);
  });

  var reduceQuery = window.matchMedia ? window.matchMedia("(prefers-reduced-motion: reduce)") : null;
  function reduced() { return !!(reduceQuery && reduceQuery.matches); }

  function syncToggle(video) {
    var t = document.querySelector('[data-toggle="' + video.id + '"]');
    if (!t) return;
    var playing = !video.paused && !video.ended;
    if (playing) t.setAttribute("data-playing", ""); else t.removeAttribute("data-playing");
    t.setAttribute("aria-label", playing ? "Pause" : "Play");
    t.classList.toggle("big", !playing && video.hasAttribute("data-waiting"));
  }
  function play(video) {
    video.muted = true;
    var p = video.play();
    if (p && p.catch) p.catch(function () { syncToggle(video); });
  }
  function toggle(video) {
    if (!video) return;
    if (video.paused) { video.removeAttribute("data-user-paused"); play(video); }
    else { video.setAttribute("data-user-paused", ""); video.pause(); }
  }
  function wire(video) {
    if (!video) return;
    video.addEventListener("play", function () { video.removeAttribute("data-waiting"); syncToggle(video); });
    video.addEventListener("pause", function () { syncToggle(video); });
    video.addEventListener("click", function () { toggle(video); });
    syncToggle(video);
  }
  document.addEventListener("click", function (ev) {
    var t = ev.target.closest ? ev.target.closest("button[data-toggle]") : null;
    if (t) toggle(document.getElementById(t.getAttribute("data-toggle")));
  });

  function playWhenSeen(video) {
    wire(video);
    var poster = function () {
      var p = video.getAttribute("data-poster");
      if (p && !video.poster) video.poster = p;
    };
    if (reduced()) { video.setAttribute("data-waiting", ""); syncToggle(video); }
    if (!("IntersectionObserver" in window)) { poster(); if (!reduced()) play(video); return; }
    new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (!e.isIntersecting) { if (!video.paused) video.pause(); return; }
        poster();
        if (!reduced() && !video.hasAttribute("data-user-paused") && e.intersectionRatio >= 0.3) play(video);
      });
    }, { threshold: [0, 0.3] }).observe(video);
  }

  var hero = document.getElementById("hero-video");
  var heroCap = document.getElementById("hero-cap");
  if (hero) {
    var caption = function () {
      if (heroCap) heroCap.textContent = hero.paused ? "Four effects in Godot · press play" : "Four effects, playing in Godot";
    };
    hero.addEventListener("play", caption);
    hero.addEventListener("pause", caption);
    caption();
    playWhenSeen(hero);
  }

  var built = document.getElementById("built-video");
  if (built) playWhenSeen(built);

  var Deal = window.ManekiDeal;
  var deckData = document.getElementById("deck-cards");
  var handEl = document.getElementById("hand");
  if (Deal && deckData && handEl) deck(JSON.parse(deckData.textContent));

  function deck(CARDS) {
    var section = document.getElementById("deck");
    var readout = document.getElementById("readout");
    var dealBtn = document.getElementById("deal");
    var dealStatus = document.getElementById("deal-status");
    var viewer = document.getElementById("viewer");
    var st = { seed: "mnfj", hand: 0, hands: Deal.hands(CARDS, "mnfj"), busy: false, pos: 0 };
    var first = handEl.querySelector(".open");
    var EXPAND = first ? first.innerHTML : "";

    function current() { return st.hands[st.hand]; }
    function el(tag, cls, text) {
      var e = document.createElement(tag);
      if (cls) e.className = cls;
      if (text != null) e.textContent = text;
      return e;
    }

    function cardEl(c, tilt) {
      var li = el("li", "slot");
      li.style.setProperty("--r", tilt.r + "deg");
      li.style.setProperty("--y", tilt.y + "px");
      var b = el("button", "card px");
      b.type = "button";
      b.setAttribute("data-id", c.id);
      b.setAttribute("aria-haspopup", "dialog");
      var pic = el("span", "pic px");
      var img = el("img");
      img.src = "site/deck/" + c.id + ".webp";
      img.width = 640; img.height = 360; img.alt = ""; img.decoding = "async";
      var open = el("span", "open px");
      open.setAttribute("aria-hidden", "true");
      open.innerHTML = EXPAND;
      pic.appendChild(img);
      pic.appendChild(open);
      var meta = el("span", "meta");
      var tag = el("span", "kind pix");
      tag.appendChild(el("span", "sr", ", "));
      tag.appendChild(document.createTextNode(c.tag));
      meta.appendChild(el("span", "nm", c.name));
      meta.appendChild(tag);
      b.appendChild(pic);
      b.appendChild(meta);
      li.appendChild(b);
      return li;
    }

    function setReadout() {
      if (readout) readout.textContent = "hand " + (st.hand + 1) + " of " + st.hands.length + " · " + CARDS.length + " cards";
    }

    function draw(animate) {
      var hand = current();
      var tilts = Deal.tilts(st.seed, st.hand, hand.length);
      var frag = document.createDocumentFragment();
      var slots = [];
      for (var i = 0; i < hand.length; i++) { var s = cardEl(CARDS[hand[i]], tilts[i]); slots.push(s); frag.appendChild(s); }
      handEl.textContent = "";
      handEl.appendChild(frag);
      setReadout();
      if (!animate || reduced() || !slots[0].animate || !dealBtn) return;
      var from = dealBtn.getBoundingClientRect();
      slots.forEach(function (s, n) {
        var r = s.getBoundingClientRect();
        var dx = from.left + from.width / 2 - (r.left + r.width / 2);
        var dy = from.top + from.height / 2 - (r.top + r.height / 2);
        s.animate([
          { transform: "translate(" + dx + "px," + dy + "px) rotate(" + (n % 2 ? 16 : -12) + "deg) scale(.3)", opacity: 0 },
          { opacity: 1, offset: 0.3 }
        ], { duration: 620, delay: n * 75, easing: "cubic-bezier(.2,.9,.25,1.06)", fill: "backwards" });
      });
    }

    function link() {
      if (!window.history || !history.replaceState) return;
      history.replaceState(null, "", location.pathname + "?deck=" + st.seed + "&hand=" + (st.hand + 1) + location.hash);
    }

    function refocus(was) {
      if (!was) return;
      var c = handEl.querySelector(".card");
      if (c) c.focus({ preventScroll: true });
    }

    function deal() {
      if (st.busy) return;
      var hadFocus = handEl.contains(document.activeElement);
      if (st.hand + 1 < st.hands.length) st.hand++;
      else { st.seed = Deal.newSeed(); st.hands = Deal.hands(CARDS, st.seed); st.hand = 0; }
      link();
      if (dealStatus) {
        dealStatus.textContent = "Hand " + (st.hand + 1) + " of " + st.hands.length + ": " +
          current().map(function (i) { return CARDS[i].name; }).join(", ") + ".";
      }
      var old = Array.prototype.slice.call(handEl.children);
      if (reduced() || !old.length || !old[0].animate) { draw(false); refocus(hadFocus); return; }
      st.busy = true;
      var gone = old.map(function (s, n) {
        return s.animate([
          { opacity: 1 },
          { transform: "translate(" + ((n % 3) - 1) * 24 + "px,56px) rotate(" + (n % 2 ? 9 : -7) + "deg)", opacity: 0 }
        ], { duration: 200, delay: n * 25, easing: "ease-in", fill: "forwards" }).finished;
      });
      Promise.all(gone).then(function () { draw(true); st.busy = false; refocus(hadFocus); },
                             function () { draw(false); st.busy = false; refocus(hadFocus); });
    }

    var q = window.URLSearchParams ? new URLSearchParams(location.search) : null;
    var qSeed = q ? (q.get("deck") || "") : "";
    if (/^[a-z0-9]{1,16}$/.test(qSeed)) {
      var linked = Deal.hands(CARDS, qSeed);
      if (linked.length) {
        st.seed = qSeed;
        st.hands = linked;
        st.hand = Math.min(Math.max((parseInt(q.get("hand"), 10) || 1) - 1, 0), linked.length - 1);
        draw(false);
      }
    }

    if (dealBtn) dealBtn.addEventListener("click", deal);
    if (section) {
      section.addEventListener("keydown", function (ev) {
        if ((ev.key !== "d" && ev.key !== "D") || ev.metaKey || ev.ctrlKey || ev.altKey || ev.repeat) return;
        var t = ev.target;
        if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
        deal();
      });
    }

    var hoverTimer = null;
    function stopPreview(b) {
      clearTimeout(hoverTimer);
      var v = b && b.querySelector("video");
      if (!v) return;
      v.pause();
      v.removeAttribute("src");
      v.load();
      v.parentNode.removeChild(v);
    }
    handEl.addEventListener("pointerover", function (ev) {
      if (ev.pointerType !== "mouse" || reduced()) return;
      var b = ev.target.closest(".card");
      if (!b || (ev.relatedTarget && b.contains(ev.relatedTarget))) return;
      clearTimeout(hoverTimer);
      hoverTimer = setTimeout(function () {
        if (b.querySelector("video") || !b.isConnected) return;
        var v = document.createElement("video");
        v.muted = true; v.loop = true; v.playsInline = true;
        v.setAttribute("muted", ""); v.setAttribute("playsinline", ""); v.setAttribute("aria-hidden", "true");
        v.src = "site/deck/" + b.getAttribute("data-id") + ".mp4";
        v.addEventListener("playing", function () { v.classList.add("on"); });
        b.querySelector(".pic").insertBefore(v, b.querySelector(".open"));
        var p = v.play();
        if (p && p.catch) p.catch(function () {});
      }, 120);
    });
    handEl.addEventListener("pointerout", function (ev) {
      var b = ev.target.closest(".card");
      if (!b || (ev.relatedTarget && b.contains(ev.relatedTarget))) return;
      stopPreview(b);
    });

    if (!viewer || typeof viewer.showModal !== "function") return;
    var vVideo = document.getElementById("v-video");
    function f(id) { return document.getElementById(id); }
    wire(vVideo);

    function fill(pos) {
      var hand = current();
      st.pos = (pos + hand.length) % hand.length;
      var c = CARDS[hand[st.pos]];
      var styleCard = !c.prompt && !!c.style;
      f("v-tag").textContent = c.tag;
      f("v-name").textContent = c.name;
      f("v-note").textContent = c.note || (c.tag === "character" ? "It follows her skeleton through the move." : "");
      f("v-note").hidden = !f("v-note").textContent;
      f("v-ask").hidden = !c.prompt;
      f("v-prompt").textContent = c.prompt || "";
      f("v-style").hidden = !styleCard;
      f("v-styleline").textContent = styleCard ? '"style": "' + c.style + '"' : "";
      f("v-pos").textContent = (st.pos + 1) + " of " + hand.length;
      vVideo.pause();
      vVideo.poster = "site/deck/" + c.id + ".webp";
      vVideo.src = "site/deck/" + c.id + ".mp4";
      vVideo.setAttribute("aria-label", c.name + ", in Godot");
      if (reduced()) { vVideo.setAttribute("data-waiting", ""); syncToggle(vVideo); }
      else play(vVideo);
    }
    function openAt(pos) {
      fill(pos);
      if (viewer.open) return;
      viewer.showModal();
      var inner = viewer.querySelector(".v-in");
      if (!reduced() && inner.animate) {
        inner.animate([{ transform: "scale(.96) rotate(-.8deg)", opacity: 0 }, { transform: "none", opacity: 1 }],
                      { duration: 220, easing: "cubic-bezier(.2,.9,.3,1)" });
      }
    }
    handEl.addEventListener("click", function (ev) {
      var b = ev.target.closest(".card");
      if (!b) return;
      stopPreview(b);
      openAt(Array.prototype.indexOf.call(handEl.querySelectorAll(".card"), b));
    });
    f("v-close").addEventListener("click", function () { viewer.close(); });
    f("v-prev").addEventListener("click", function () { fill(st.pos - 1); });
    f("v-next").addEventListener("click", function () { fill(st.pos + 1); });
    viewer.addEventListener("click", function (ev) { if (ev.target === viewer) viewer.close(); });
    viewer.addEventListener("keydown", function (ev) {
      if (ev.key === "ArrowLeft") { fill(st.pos - 1); ev.preventDefault(); }
      else if (ev.key === "ArrowRight") { fill(st.pos + 1); ev.preventDefault(); }
    });
    viewer.addEventListener("close", function () {
      vVideo.pause();
      vVideo.removeAttribute("src");
      vVideo.load();
      var back = handEl.querySelectorAll(".card")[st.pos];
      if (back) back.focus();
    });
  }

  function fmt(n) {
    if (n < 1000) return String(n);
    if (n < 10000) return (Math.floor(n / 100) / 10).toFixed(1).replace(/\.0$/, "") + "k";
    return Math.round(n / 1000) + "k";
  }

  function show(n) {
    if (typeof n !== "number" || !isFinite(n) || n < 1) return;
    var text = fmt(n);
    var spans = document.querySelectorAll("[data-stars]");
    for (var i = 0; i < spans.length; i++) {
      var word = document.createElement("span");
      word.className = "sr";
      word.textContent = n === 1 ? " star" : " stars";
      spans[i].textContent = text;
      spans[i].appendChild(word);
      spans[i].hidden = false;
    }
  }

  var KEY = "maneki-vfx:stars";
  try {
    var cached = JSON.parse(window.sessionStorage.getItem(KEY) || "null");
    if (cached && Date.now() - cached.t < 10 * 60 * 1000) { show(cached.n); return; }
  } catch (e) { cached = null; }

  if (!window.fetch) return;
  window.fetch("https://api.github.com/repos/" + REPO, { credentials: "omit", referrerPolicy: "no-referrer" })
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (d) {
      if (!d || typeof d.stargazers_count !== "number") return;
      show(d.stargazers_count);
      try { window.sessionStorage.setItem(KEY, JSON.stringify({ n: d.stargazers_count, t: Date.now() })); } catch (e) { d = null; }
    })
    .catch(function () { return null; });
})();
