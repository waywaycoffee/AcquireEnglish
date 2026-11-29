/**
 * AcquireEnglish ↔ H5 JS Bridge (WebView).
 *
 * H5 → App: AcquireNceHost.postMessage(JSON.stringify({ type, ... }))
 * App → H5: window.AcquireNcePlayer.applyConfig / loadManifest / seekTo / …
 *
 * Also works in plain browser: posts bubble as CustomEvent('ae-nce-bridge').
 */
(function (global) {
  'use strict';

  function post(type, payload) {
    var msg = Object.assign({ type: String(type || '') }, payload || {});
    var raw = JSON.stringify(msg);
    try {
      if (global.AcquireNceHost && typeof global.AcquireNceHost.postMessage === 'function') {
        global.AcquireNceHost.postMessage(raw);
      }
    } catch (_) { /* ignore */ }
    try {
      global.dispatchEvent(new CustomEvent('ae-nce-bridge', { detail: msg }));
    } catch (_) { /* ignore */ }
    return msg;
  }

  global.AcquireNceBridge = {
    post: post,
    ready: function (info) { return post('ready', info || {}); },
    sentenceComplete: function (info) { return post('sentenceComplete', info || {}); },
    lessonComplete: function (info) { return post('lessonComplete', info || {}); },
    requestShadow: function (info) { return post('requestShadow', info || {}); },
    favorite: function (info) { return post('favorite', info || {}); },
    progress: function (info) { return post('progress', info || {}); },
    error: function (info) { return post('error', info || {}); },
  };
})(window);
