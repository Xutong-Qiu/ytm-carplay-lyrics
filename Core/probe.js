// Runs inside music.youtube.com. Observes the player, and passes every call on unchanged.
// One exception: on iPhone the web player empties itself when the page goes to the background, even for
// Premium members, whose plan includes background play. For them only, the page is not told it is hidden.
(function () {
  if (window.__lyricProbe) return;
  window.__lyricProbe = true;
  const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.probe;
  if (!handler) return;
  let last = 0;
  let pagePausedAt = 0;
  let playError = '';
  // Trace of who touches the player around the moment the page goes to the background.
  let traces = [], live = 0, adsSeen = 0;
  function state() {
    const v = document.querySelector('video');
    return v ? 't=' + v.currentTime.toFixed(1) + ' paused=' + v.paused + ' ready=' + v.readyState + ' net=' + v.networkState : 'no video';
  }
  function caller() {
    return (new Error().stack || '').split('\n').slice(2, 6).map(function (l) {
      return l.replace(/https?:\/\/[^\s?]*\/([^\/\s?:]*)[^\s:]*/, '$1');
    }).join(' < ').slice(0, 220);
  }
  function trace(text) {
    const row = new Date().toISOString().slice(17, 23) + ' ' + text + ' | ' + state();
    if (live > 0) { live--; handler.postMessage({ source: 'trace', text: row }); return; }
    traces.push(row);
    if (traces.length > 15) traces.shift();
  }
  const realState = Object.getOwnPropertyDescriptor(Document.prototype, 'visibilityState').get;
  const realHidden = Object.getOwnPropertyDescriptor(Document.prototype, 'hidden').get;
  function isHidden() { return realState.call(document) === 'hidden'; }
  // 141 and 774 are the high-quality audio formats YouTube only offers to Premium accounts.
  // Some videos lack them for Premium members too, so this only ever switches on. Another account loads a new page.
  // PREMIUM = YES in Local.xcconfig says so from the start, before any song has loaded.
  let premium = window.__lyricProbePremium === true;
  function checkPremium() {
    try {
      const f = document.querySelector('#movie_player').getPlayerResponse().streamingData.adaptiveFormats;
      if (f.some(function (x) { return x.itag === 141 || x.itag === 774; })) premium = true;
    } catch (e) {}
    return premium;
  }
  // The first song may start with the screen already locked. The page was told it is hidden then, so tell it otherwise.
  let telling = false;
  ['loadedmetadata', 'playing'].forEach(function (n) {
    document.addEventListener(n, function (e) {
      if (premium || !(e.target instanceof HTMLVideoElement) || !checkPremium() || !isHidden()) return;
      telling = true;
      document.dispatchEvent(new Event('visibilitychange'));
      telling = false;
    }, true);
  });
  Object.defineProperty(document, 'visibilityState', { configurable: true, get: function () { return premium ? 'visible' : realState.call(document); } });
  Object.defineProperty(document, 'hidden', { configurable: true, get: function () { return premium ? false : realHidden.call(document); } });
  // iOS pauses videos with a picture about 0.13 seconds before it hides the page. Play on, but only right then:
  // any other pause has another reason, such as the user, or a car that was switched off.
  let hiddenAt = 0, systemPausedAt = 0, playedOnAt = 0, outputLostAt = 0, held = false;
  function playOn() {
    const late = systemPausedAt - hiddenAt;
    if (!premium || !isHidden() || late < -500 || late > 2000) return;
    const v = document.querySelector('video');
    [50, 400, 1200, 2500].forEach(function (delay) {
      setTimeout(function () {
        if (!isHidden() || !v.paused || !v.readyState || pagePausedAt >= systemPausedAt || Date.now() - outputLostAt < 5000) return;
        trace('play on');
        playedOnAt = Date.now();
        v.play();
      }, delay);
    });
  }
  // The app calls this when the car or the headphones are gone. iOS has paused the music; it must not go on from the phone.
  // iOS does not pause a song that is still loading. So that one is held until the user does something.
  window.__lyricProbeOutputLost = function () {
    const v = document.querySelector('video'), loading = waitingForNext || !!v && v.readyState < 3;
    outputLostAt = Date.now();
    if (loading) held = true;
    trace('output lost' + (loading ? ', song held' : ''));
    stopWaiting();
    if (v && !v.paused && (loading || Date.now() - playedOnAt < 3000)) v.pause();
  };
  ['pointerup', 'keydown', 'playing'].forEach(function (n) { window.addEventListener(n, function () { held = false; }, true); });
  document.addEventListener('pause', function (e) {
    if (!(e.target instanceof HTMLMediaElement) || Date.now() - pagePausedAt < 500) return;
    systemPausedAt = Date.now();
    playOn();
  }, true);
  // Between two songs the sound stops. In the background iOS then takes the sound output back and does not
  // return it without a tap, so the next song stays silent. A silent track covers the gap.
  let silence = null, silenceTimer = 0;
  function silentTrack() {
    const rate = 8000, n = rate * 5, b = new DataView(new ArrayBuffer(44 + n));
    function text(at, t) { for (let i = 0; i < t.length; i++) b.setUint8(at + i, t.charCodeAt(i)); }
    text(0, 'RIFF'); b.setUint32(4, 36 + n, true); text(8, 'WAVEfmt '); b.setUint32(16, 16, true);
    b.setUint16(20, 1, true); b.setUint16(22, 1, true); b.setUint32(24, rate, true); b.setUint32(28, rate, true);
    b.setUint16(32, 1, true); b.setUint16(34, 8, true); text(36, 'data'); b.setUint32(40, n, true);
    for (let i = 0; i < n; i++) b.setUint8(44 + i, 128);
    return URL.createObjectURL(new Blob([b.buffer], { type: 'audio/wav' }));
  }
  function startSilence() {
    if (!premium || !isHidden()) return;
    clearTimeout(silenceTimer);
    silenceTimer = setTimeout(stopSilence, 200000);
    if (!silence) {
      silence = new Audio(silentTrack());
      silence.loop = true;
      // Tell the app at once: it takes the sound output only while the page does not have it.
      ['play', 'pause'].forEach(function (n) { silence.addEventListener(n, function () { snap('silence'); }); });
    }
    if (!silence.paused) return;
    silence.muted = false;
    play.call(silence).then(function () { trace('silence on'); }, function (e) { trace('silence refused ' + e.name); });
  }
  function stopSilence() {
    clearTimeout(silenceTimer);
    if (silence && !silence.paused) { pause.call(silence); trace('silence off'); }
  }
  // If the next song still does not start, ask the app: a script the app runs counts as a tap.
  // The page empties the player at the end of a song, so no "ended" event arrives; the last 3 seconds stand for it.
  let waitingForNext = false, waitingSince = 0, lastNudge = 0;
  function waitForSong(already) { waitingForNext = true; waitingSince = Date.now() - already; live = Math.max(live, 60); }
  function stopWaiting() { waitingForNext = false; stopSilence(); }
  function left(v) { return v.duration - v.currentTime; }
  document.addEventListener('timeupdate', function (e) {
    const v = e.target;
    if (!(v instanceof HTMLVideoElement) || v.paused) return;
    if (left(v) < 3) {
      if (!waitingForNext) { waitForSong(0); trace('song ends'); }
      startSilence();
    } else if (v.currentTime > 1 && settled(v)) {
      stopWaiting();
    }
    // After a tap on "next" or "play" iOS takes the silent track for the page's player, also when it is over. CarPlay then
    // shows the song that plays as paused, and the car's volume control does nothing. iOS passes over a muted track.
    // Not before the song is heard: until then the silent track helps to keep the sound output.
    if (silence && silence.paused && v.readyState > 2) silence.muted = true;
  }, true);
  function nudge(why) {
    if ((isHidden() && !premium) || Date.now() - lastNudge < 3000) return;
    lastNudge = Date.now();
    trace('nudge: ' + why);
    handler.postMessage({ source: 'nudge' });
  }
  function checkNext() {
    const waited = Date.now() - waitingSince, v = document.querySelector('video');
    if (!waitingForNext || waited < 7000 || !v || (!v.paused && v.readyState > 2)) return;
    // Without network, in a tunnel say, the page comes up with the song much later. So in the background keep trying, but less often.
    if (waited > (isHidden() ? 180000 : 22000)) { stopWaiting(); trace('gave up on the next song'); return; }
    if (waited < 22000 || Date.now() - lastNudge > 15000) nudge('no next song');
  }
  // A widget button changed the song. The old one can go on for a moment, which says nothing about the new one.
  let commandAt = 0, commandSrc = '';
  function command(v) { commandAt = Date.now(); commandSrc = v.currentSrc; }
  function settled(v) { return Date.now() - commandAt > 4000 || v.currentSrc !== commandSrc; }
  window.__lyricProbeCommand = function (name, args) {
    const v = document.querySelector('video'), controls = window.__lyricProbeControls;
    if (!v || !controls) return 'page not ready';
    const starts = name !== 'toggle' || v.paused;
    live = Math.max(live, 60);
    command(v);
    if (starts) { held = false; startSilence(); } else stopWaiting();
    const result = controls[name].apply(null, args);
    trace('widget ' + name + ' -> ' + result);
    if (starts && result === 'ok') waitForSong(3000);
    else if (!waitingForNext) stopSilence();
    return result;
  };
  // The buttons of the steering wheel, the lock screen and CarPlay's own player end up in the page's handlers.
  const session = window.MediaSession && MediaSession.prototype, setHandler = session && session.setActionHandler;
  if (setHandler) session.setActionHandler = function (name, handler) {
    return setHandler.call(this, name, typeof handler !== 'function' ? handler : function () {
      const v = document.querySelector('video');
      const skips = (name === 'nexttrack' || name === 'previoustrack') && v && isHidden() && (!v.paused || waitingForNext);
      trace('remote ' + name);
      if (name === 'pause' || name === 'stop') stopWaiting(); else held = false;
      if (skips) { command(v); startSilence(); }
      const result = handler.apply(this, arguments);
      if (skips) waitForSong(3000);
      return result;
    });
  };
  window.__lyricProbeResume = function () {
    const v = document.querySelector('video'), player = document.querySelector('#movie_player');
    if (!v || !waitingForNext) return 'nothing to do';
    if (v.ended) {
      const result = window.__lyricProbeControls ? window.__lyricProbeControls.next() : 'no controls';
      if (result === 'no next song') stopWaiting();
      return 'next: ' + result;
    }
    // After a refused start the player believes it is playing, and playVideo() does nothing.
    if (v.src || v.srcObject || !player) v.play(); else player.playVideo();
    return 'play';
  };
  // The window sees the event before any listener of the page.
  window.addEventListener('visibilitychange', function (e) {
    if (telling) return;
    if (checkPremium()) e.stopImmediatePropagation();
    if (isHidden()) {
      live = 150;
      traces.splice(0).forEach(function (t) { handler.postMessage({ source: 'trace', text: t }); });
      trace('HIDDEN premium=' + premium + ' ads=' + adsSeen);
      hiddenAt = Date.now();
      playOn();
    } else {
      trace('VISIBLE');
      live = 0;
    }
    snap('visibility');
  }, true);
  ['pause', 'play', 'playing', 'emptied', 'loadstart', 'abort', 'error', 'ended', 'waiting', 'stalled', 'seeking'].forEach(function (n) {
    document.addEventListener(n, function (e) {
      if (e.target instanceof HTMLMediaElement) trace('event ' + n + (e.target.error ? ' code=' + e.target.error.code : ''));
    }, true);
  });
  ['src', 'srcObject'].forEach(function (name) {
    const d = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, name);
    if (!d || !d.set) return;
    Object.defineProperty(HTMLMediaElement.prototype, name, {
      configurable: true, enumerable: d.enumerable, get: d.get,
      set: function (x) { trace('page sets ' + name + (x ? '' : ' empty') + ' by ' + caller()); return d.set.call(this, x); }
    });
  });
  const realLoad = HTMLMediaElement.prototype.load;
  HTMLMediaElement.prototype.load = function () { trace('page calls load by ' + caller()); return realLoad.apply(this, arguments); };
  // Tells a pause made by the page from one made by iOS, and records why a play() was refused.
  const proto = HTMLMediaElement.prototype, pause = proto.pause, play = proto.play;
  proto.pause = function () {
    pagePausedAt = Date.now();
    trace('page calls pause by ' + caller());
    // Someone paused before the song was over. A song change also begins with a pause, but empties the player in the same
    // moment, and a pause at 0:00 is the page giving up on the next song.
    const v = this;
    if (waitingForNext && v instanceof HTMLVideoElement) Promise.resolve().then(function () {
      if (v.paused && v.currentTime > 0 && left(v) > 0.3) stopWaiting();
    });
    return pause.apply(this, arguments);
  };
  proto.play = function () {
    trace((held ? 'held: ' : '') + 'page calls play by ' + caller());
    if (held && this instanceof HTMLVideoElement) return Promise.reject(new DOMException('The sound output is gone.', 'NotAllowedError'));
    const result = play.apply(this, arguments);
    if (result && result.then) {
      result.then(function () { playError = ''; }, function (e) { playError = e.name; if (e.name === 'NotAllowedError' && isHidden() && waitingForNext) nudge('play refused'); trace('play refused ' + e.name + ': ' + String(e.message).slice(0, 120)); snap('playrefused'); });
    }
    return result;
  };
  function snap(source) {
    const now = Date.now();
    if (source === 'timeupdate' && now - last < 400) return;
    last = now;
    const v = document.querySelector('video');
    const m = navigator.mediaSession && navigator.mediaSession.metadata;
    let loggedIn = null;
    try { loggedIn = window.ytcfg ? !!window.ytcfg.get('LOGGED_IN') : null; } catch (e) {}
    const player = document.querySelector('.html5-video-player');
    if (player && player.classList.contains('ad-showing')) adsSeen++;
    const song = window.__lyricProbeControls ? window.__lyricProbeControls.current() : {};
    handler.postMessage({
      source: source,
      videoId: song.videoId || '',
      listId: song.listId || '',
      listTitle: song.listTitle || '',
      title: m ? m.title : '',
      pageTitle: ((document.querySelector('ytmusic-player-bar .title') || {}).textContent || '').trim(),
      artist: m ? m.artist : '',
      album: m ? m.album : '',
      artwork: m && m.artwork && m.artwork.length ? m.artwork[m.artwork.length - 1].src : '',
      position: v && isFinite(v.currentTime) ? v.currentTime : -1,
      duration: v && isFinite(v.duration) ? v.duration : -1,
      paused: v ? v.paused : true,
      rate: v ? v.playbackRate : 1,
      ad: !!(player && player.classList.contains('ad-showing')),
      pausedByPage: now - pagePausedAt < 500,
      playError: playError,
      silence: !!silence && !silence.paused,
      hidden: isHidden(),
      loggedIn: loggedIn
    });
  }
  // Media events do not bubble, so listen in the capture phase.
  ['timeupdate', 'play', 'playing', 'pause', 'seeked', 'ended', 'loadedmetadata'].forEach(function (n) {
    document.addEventListener(n, function () { snap(n); }, true);
  });
  setInterval(function () { snap('timer'); checkNext(); }, 1000);
})();
