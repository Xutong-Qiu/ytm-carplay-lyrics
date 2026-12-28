// Runs inside the desktop page of music.youtube.com. The app calls these functions when a widget button is tapped.
// They only use what the page itself uses for a click. Each command returns 'ok' or the reason it could not.
(function () {
  if (window.__lyricProbeControls) return;
  function player() {
    const p = document.querySelector('#movie_player');
    return p && p.playVideo ? p : null;
  }
  function inAd() { return !!document.querySelector('.html5-video-player.ad-showing'); }
  // The page keeps its queue in one store. It is right even when the page is hidden and draws nothing.
  function queue() {
    const names = ['ytmusic-app', 'ytmusic-player-queue', 'ytmusic-player-bar'];
    for (let i = 0; i < names.length; i++) {
      try { const q = document.querySelector(names[i]).getState().queue; if (q && q.items) return q; } catch (e) {}
    }
    return null;
  }
  // A song that has both a plain and a video version comes as one queue item with two entries.
  function versions(item) {
    const pair = item && item.playlistPanelVideoWrapperRenderer;
    if (!pair) return item && item.playlistPanelVideoRenderer ? [item.playlistPanelVideoRenderer] : [];
    return [pair.primaryRenderer].concat((pair.counterpart || []).map(function (c) { return c.counterpartRenderer; }))
      .map(function (r) { return r && r.playlistPanelVideoRenderer; }).filter(Boolean);
  }
  function watch(entry) { return (entry && entry.navigationEndpoint && entry.navigationEndpoint.watchEndpoint) || {}; }
  function text(t) {
    return t ? (t.simpleText || (t.runs || []).map(function (r) { return r.text; }).join('')).trim() : '';
  }
  function selected(q) {
    return q ? q.items.findIndex(function (i) { return versions(i).some(function (v) { return v.selected; }); }) : -1;
  }
  // The next songs are still on their way. The page's own next button waits for them.
  function loading(q) {
    if (!q) return false;
    const list = (document.querySelector('ytmusic-app') || {}).queue || {};
    return !!(q.isGenerating || list.pendingFetchItemsRequest || (q.autoplay && list.pendingFetchAutomixItemsRequest));
  }
  // What a click on a link of the page does. The page listens for this event on the document.
  function go(endpoint) {
    document.dispatchEvent(new CustomEvent('yt-navigate', { bubbles: true, composed: true, detail: { endpoint: endpoint } }));
  }
  // After a refused start the player believes it is playing, and playVideo() does nothing.
  function start(v, p) { if (v.src || v.srcObject) v.play(); else p.playVideo(); }
  function button(name) { return document.querySelector('ytmusic-player-bar .' + name); }

  function toggle() {
    const v = document.querySelector('video'), p = player();
    if (!p || !v || (!v.readyState && selected(queue()) < 0)) return 'no song loaded';
    if (v.paused) start(v, p); else p.pauseVideo();
    return 'ok';
  }

  function next() {
    const q = queue(), at = selected(q);
    if (at < 0) return loading(q) ? 'queue still loading' : 'no song loaded';
    const more = q.autoplay ? q.automixItems || [] : [];
    const following = q.items[at + 1] || more[0] || (q.repeatMode === 'ALL' ? q.items[0] : null);
    if (!following && !loading(q)) return 'no next song';
    const b = button('next-button');
    if (b) { b.click(); return 'ok'; }
    // The page may not have drawn its buttons yet if it was hidden soon after loading.
    if (!following) return 'queue still loading';
    go(versions(following)[0].navigationEndpoint);
    return 'ok';
  }

  // As the page's own button: after the first 5 seconds it goes back to the start of the song, and a paused song stays
  // paused. Before that it goes one song back.
  function previous() {
    const q = queue(), at = selected(q), p = player();
    if (!p || at < 0) return loading(q) ? 'queue still loading' : 'no song loaded';
    const b = button('previous-button');
    if (!inAd() && (at === 0 || p.getCurrentTime() > 5)) { p.seekTo(0, true); return 'back to the start'; }
    if (b) b.click();
    else if (at > 0) go(versions(q.items[at - 1])[0].navigationEndpoint);
    return 'ok';
  }

  // Empty for about a second after play(), while the page fills its queue.
  function current() {
    const none = { videoId: '', listId: '', listTitle: '' };
    try {
      const q = queue(), at = selected(q);
      if (at < 0) return none;
      const all = versions(q.items[at]), p = player();
      const data = p && p.getVideoData && !inAd() ? p.getVideoData() : {};
      // The player knows which song, and which version of it, really plays. During an ad only the queue knows.
      const entry = all.find(function (v) { return v.videoId === data.video_id; }) || all[0];
      const title = text(q.header && q.header.subtitle);
      let list = watch(entry).playlistId;
      // The first song of a radio does not name its list, but the songs waiting after it do.
      if (!list && title) {
        const other = q.items.concat(q.automixItems || []).find(function (i) { return watch(versions(i)[0]).playlistId; });
        list = other && watch(versions(other)[0]).playlistId;
      }
      return { videoId: data.video_id || entry.videoId || '', listId: list || '', listTitle: title };
    } catch (e) { return none; }
  }

  // Starts a song, a playlist, or a song inside a playlist, in the same page. Either id may be empty.
  function play(videoId, listId) {
    videoId = videoId || '';
    listId = (listId || '').replace(/^VL/, '');
    if (!videoId && !listId) return 'nothing to play';
    const p = player(), before = queue();
    if (!p || !before) return 'page not ready';
    const was = current();
    const target = {};
    if (videoId) target.videoId = videoId;
    if (listId) target.playlistId = listId;
    go(videoId ? { watchEndpoint: target } : { watchPlaylistEndpoint: target });
    const after = queue();
    if (videoId && was.videoId === videoId) {
      // The page keeps a song that is already loaded as it is, also when it is paused.
      const v = document.querySelector('video');
      if (v && v.paused) start(v, p);
      return 'ok';
    }
    return after !== before ? 'ok' : 'page did not react';
  }

  // The user's playlists from the menu on the left of the page. Empty when signed out.
  function playlists() {
    const found = [];
    try {
      const app = document.querySelector('ytmusic-app'), menu = document.querySelector('ytmusic-guide-renderer');
      const guide = (app && app.guideData) || (menu && menu.data) || {};
      (guide.items || []).forEach(function (section) {
        ((section.guideSectionRenderer || {}).items || []).forEach(function (item) {
          const entry = item.guideEntryRenderer || {};
          const id = (((entry.navigationEndpoint || {}).browseEndpoint || {}).browseId || '');
          const title = text(entry.formattedTitle);
          // A playlist page is named VL and then the id of the playlist.
          if (id.indexOf('VL') === 0 && title) found.push({ listId: id.slice(2), title: title });
        });
      });
    } catch (e) {}
    return found;
  }

  window.__lyricProbeControls = { toggle: toggle, next: next, previous: previous, current: current, play: play, playlists: playlists };
})();

// The page is made for a mouse. In a list of songs only the picture and the title react to a click, and pointing at a row
// makes buttons appear on top of the title. With a finger that costs the tap, or it lands on one of those buttons.
(function () {
  if (window.__lyricProbeTaps) return;
  window.__lyricProbeTaps = true;
  const rows = ['ytmusic-responsive-list-item-renderer', 'ytmusic-player-queue-item'];
  // Rows look the same with and without a finger on them: the menu button always, and no thumbs, tick box or duration.
  const style = document.createElement('style');
  style.textContent = rows.map(function (row) {
    return row + ' { cursor: pointer !important; }' +
      row + ' .menu.' + row + ' { flex-basis: auto !important; overflow: visible !important;' +
      ' --ytmusic-menu-renderer-overflow-button-opacity: 1 !important; --ytmusic-menu-renderer-top-level-buttons-display: none !important; }' +
      row + ' yt-checkbox-renderer, ' + row + ' .fixed-columns.' + row + ', ' + row + ' .duration.' + row + ' { display: none !important; }';
  }).join('');
  document.documentElement.appendChild(style);
  // A tap anywhere else on a song's row plays the song, like a tap on its title or, in the queue, on its picture.
  document.addEventListener('click', function (e) {
    const item = e.target.closest && e.target.closest(rows.join());
    if (!item || item.hasAttribute('is-interactive_')) return;
    if (e.target.closest('a, button, input, [role="button"], ytmusic-item-thumbnail-overlay-renderer, ytmusic-menu-renderer')) return;
    // In the queue the button of the song that is playing would pause it.
    const target = item.matches(rows[0]) ? item.querySelector('.title-column a[href]')
      : !/playing|loading/.test(item.getAttribute('play-button-state')) && item.querySelector('ytmusic-play-button-renderer');
    if (target) target.click();
  });
})();
