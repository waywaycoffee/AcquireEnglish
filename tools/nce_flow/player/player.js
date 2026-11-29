/**
 * AcquireEnglish NCE-style sentence player (EchoFlow / nce-flow inspired).
 *
 * Manifest modes:
 * - timeline: one audioUrl + sentences[{start,end,en,cn}]
 * - segments: each sentence has its own audioUrl (TTS pack adaptation)
 */
(function (global) {
  'use strict';

  var SPEED_STEPS = [0.75, 1, 1.25, 1.5, 1.75, 2];
  var state = {
    manifest: null,
    index: 0,
    lang: 'bi',
    rate: 1,
    loopSingle: false,
    playing: false,
    vocabWords: [],
    highlightWords: [],
    mode: 'timeline',
  };

  var els = {};
  var audio = null;
  var rafId = 0;
  var segmentTimer = 0;

  function qs(sel) { return document.querySelector(sel); }

  function clampIndex(i) {
    var n = (state.manifest && state.manifest.sentences) ? state.manifest.sentences.length : 0;
    if (n <= 0) return 0;
    return Math.max(0, Math.min(n - 1, i | 0));
  }

  function escapeHtml(s) {
    return String(s || '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function highlightEn(text) {
    var words = (state.highlightWords || []).concat(state.vocabWords || [])
      .map(function (w) { return String(w || '').trim(); })
      .filter(Boolean);
    if (!words.length) return escapeHtml(text);
    var uniq = Array.from(new Set(words.map(function (w) { return w.toLowerCase(); })));
    var re = new RegExp('\\b(' + uniq.map(function (w) {
      return w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    }).join('|') + ')\\b', 'gi');
    return escapeHtml(text).replace(re, '<mark>$1</mark>');
  }

  function currentSentence() {
    var list = (state.manifest && state.manifest.sentences) || [];
    return list[state.index] || null;
  }

  function postProgress(extra) {
    if (!global.AcquireNceBridge) return;
    var s = currentSentence();
    global.AcquireNceBridge.progress(Object.assign({
      lessonId: state.manifest && state.manifest.lessonId,
      index: state.index,
      total: (state.manifest && state.manifest.sentences || []).length,
      sentenceId: s && (s.id || String(state.index)),
      en: s && s.en,
      cn: s && s.cn,
      playing: state.playing,
      rate: state.rate,
      lang: state.lang,
      loopSingle: state.loopSingle,
    }, extra || {}));
  }

  function reflectChrome() {
    document.body.classList.remove('mode-en', 'mode-bi', 'mode-cn');
    document.body.classList.add('mode-' + state.lang);
    Array.prototype.forEach.call(els.langSeg.querySelectorAll('[data-mode]'), function (btn) {
      btn.classList.toggle('active', btn.dataset.mode === state.lang);
    });
    els.btnSpeed.textContent = state.rate.toFixed(2).replace(/\.00$/, '.0').replace(/0$/, '') + '×';
    if (els.btnSpeed.textContent === '1×') els.btnSpeed.textContent = '1.0×';
    els.btnLoop.setAttribute('aria-pressed', state.loopSingle ? 'true' : 'false');
    els.btnPlay.textContent = state.playing ? '❚❚' : '▶';
  }

  function renderList() {
    var list = (state.manifest && state.manifest.sentences) || [];
    if (!list.length) {
      els.list.innerHTML = '<div class="empty">暂无句子。请注入 manifest 或打开演示课。</div>';
      return;
    }
    els.list.innerHTML = list.map(function (s, i) {
      var en = highlightEn(s.en || s.text || '');
      var cn = escapeHtml(s.cn || s.translation || '');
      var cls = 'sentence' + (i === state.index ? ' active' : '') +
        ((state.highlightWords || []).length ? ' vocab-hit' : '');
      return (
        '<article class="' + cls + '" data-i="' + i + '" role="button" tabindex="0">' +
          '<p class="en">' + en + '</p>' +
          (cn ? '<p class="cn">' + cn + '</p>' : '') +
        '</article>'
      );
    }).join('');
  }

  function scrollActive() {
    var node = els.list.querySelector('.sentence.active');
    if (node && node.scrollIntoView) {
      node.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    }
  }

  function stopWatch() {
    if (rafId) cancelAnimationFrame(rafId);
    rafId = 0;
    if (segmentTimer) clearTimeout(segmentTimer);
    segmentTimer = 0;
  }

  function setPlaying(flag) {
    state.playing = !!flag;
    reflectChrome();
  }

  function onSentenceEnded(fromUser) {
    var s = currentSentence();
    if (global.AcquireNceBridge && s) {
      global.AcquireNceBridge.sentenceComplete({
        lessonId: state.manifest && state.manifest.lessonId,
        index: state.index,
        sentenceId: s.id || String(state.index),
        en: s.en || s.text,
        cn: s.cn || s.translation,
      });
    }
    if (state.loopSingle && !fromUser) {
      playIndex(state.index, { auto: true });
      return;
    }
    var total = (state.manifest.sentences || []).length;
    if (state.index + 1 < total) {
      playIndex(state.index + 1, { auto: true });
      return;
    }
    setPlaying(false);
    if (global.AcquireNceBridge) {
      global.AcquireNceBridge.lessonComplete({
        lessonId: state.manifest && state.manifest.lessonId,
        total: total,
      });
    }
  }

  function watchTimeline() {
    stopWatch();
    var s = currentSentence();
    if (!s) return;
    var end = Number(s.end) || 0;
    var tick = function () {
      if (!state.playing) return;
      if (end > 0 && audio.currentTime >= end - 0.04) {
        audio.pause();
        setPlaying(false);
        onSentenceEnded(false);
        return;
      }
      rafId = requestAnimationFrame(tick);
    };
    rafId = requestAnimationFrame(tick);
  }

  function playTimeline(s, opts) {
    var start = Math.max(0, Number(s.start) || 0);
    var url = (state.manifest && state.manifest.audioUrl) || '';
    if (!url) {
      speakFallback(s, { reason: 'empty_timeline_url' });
      return;
    }
    var needLoad = !audio.src || audio.dataset.url !== url;
    var seekAndPlay = function () {
      try { audio.playbackRate = state.rate; } catch (_) {}
      var doSeek = function () {
        try { audio.currentTime = start; } catch (_) {}
        var p = audio.play();
        if (p && p.catch) p.catch(function () { setPlaying(false); });
        setPlaying(true);
        watchTimeline();
        postProgress({ source: 'timeline' });
      };
      if (audio.readyState >= 1) doSeek();
      else audio.addEventListener('loadedmetadata', doSeek, { once: true });
    };
    if (needLoad) {
      audio.dataset.url = url;
      audio.src = url;
      audio.load();
    }
    seekAndPlay();
  }

  function playSegment(s) {
    var url = s.audioUrl || s.audio_url || '';
    if (!url) {
      speakFallback(s, { reason: 'empty_url' });
      return;
    }
    stopWatch();
    audio.dataset.url = url;
    audio.src = url;
    audio.load();
    var startPlay = function () {
      try { audio.playbackRate = state.rate; } catch (_) {}
      try { audio.currentTime = 0; } catch (_) {}
      var p = audio.play();
      if (p && p.catch) {
        p.catch(function () {
          speakFallback(s, { reason: 'play_rejected' });
        });
      }
      setPlaying(true);
      postProgress({ source: 'segments' });
    };
    var onMeta = function () { startPlay(); };
    var onErr = function () {
      audio.removeEventListener('loadedmetadata', onMeta);
      speakFallback(s, { reason: 'load_error' });
    };
    audio.addEventListener('error', onErr, { once: true });
    if (audio.readyState >= 1) startPlay();
    else audio.addEventListener('loadedmetadata', onMeta, { once: true });
  }

  function speakFallback(s, meta) {
    meta = meta || {};
    stopWatch();
    setPlaying(false);
    if (!global.speechSynthesis) {
      if (global.AcquireNceBridge) {
        global.AcquireNceBridge.error({
          message: '暂无可用音频，且设备不支持朗读',
          reason: meta.reason || 'no_speech',
        });
      }
      return;
    }
    try { global.speechSynthesis.cancel(); } catch (_) {}
    var u = new SpeechSynthesisUtterance(s.en || s.text || '');
    u.lang = 'en-US';
    u.rate = Math.max(0.7, Math.min(1.4, state.rate));
    u.onend = function () { onSentenceEnded(false); };
    u.onerror = function () {
      setPlaying(false);
      if (global.AcquireNceBridge) {
        global.AcquireNceBridge.error({
          message: '系统朗读失败',
          reason: 'speech_error',
        });
      }
    };
    setPlaying(true);
    global.speechSynthesis.speak(u);
    postProgress({ source: 'tts-fallback', reason: meta.reason || 'empty_url' });
  }

  function playIndex(i, opts) {
    opts = opts || {};
    state.index = clampIndex(i);
    renderList();
    scrollActive();
    reflectChrome();
    var s = currentSentence();
    if (!s) return;
    if (state.mode === 'segments') playSegment(s);
    else playTimeline(s, opts);
  }

  function pauseAll() {
    stopWatch();
    try { audio.pause(); } catch (_) {}
    try { if (global.speechSynthesis) global.speechSynthesis.cancel(); } catch (_) {}
    setPlaying(false);
    postProgress({ paused: true });
  }

  function togglePlay() {
    if (state.playing) {
      pauseAll();
      return;
    }
    playIndex(state.index, { auto: false });
  }

  function applyManifest(raw) {
    var m = raw && typeof raw === 'object' ? raw : null;
    if (!m) throw new Error('invalid manifest');
    var sentences = Array.isArray(m.sentences) ? m.sentences : [];
    state.manifest = {
      schemaVersion: m.schemaVersion || 1,
      lessonId: m.lessonId || m.id || 'lesson',
      title: m.title || '句子点读',
      subtitle: m.subtitle || m.sub || '',
      audioUrl: m.audioUrl || m.audio_url || '',
      mode: m.mode || ((m.audioUrl || m.audio_url) ? 'timeline' : 'segments'),
      sentences: sentences.map(function (s, i) {
        return {
          id: s.id != null ? String(s.id) : String(i),
          en: s.en || s.text || '',
          cn: s.cn || s.translation || '',
          start: Number(s.start) || 0,
          end: Number(s.end) || 0,
          audioUrl: s.audioUrl || s.audio_url || '',
        };
      }),
    };
    state.mode = state.manifest.mode === 'segments' ? 'segments' : 'timeline';
    if (typeof m.initialIndex === 'number') state.index = clampIndex(m.initialIndex);
    if (m.langMode) state.lang = m.langMode;
    if (typeof m.rate === 'number') state.rate = m.rate;
    if (Array.isArray(m.highlightWords)) state.highlightWords = m.highlightWords;
    els.title.textContent = state.manifest.title;
    els.sub.textContent = state.manifest.subtitle ||
      (state.mode === 'timeline' ? '时间轴点读' : '分句音频点读');
    renderList();
    reflectChrome();
    postProgress({ loaded: true });
  }

  function applyConfig(cfg) {
    cfg = cfg || {};
    if (cfg.theme === 'light' || cfg.theme === 'dark') {
      document.documentElement.classList.remove('light-theme', 'dark-theme');
      document.documentElement.classList.add(cfg.theme + '-theme');
      try { localStorage.setItem('ae_nce_theme', cfg.theme); } catch (_) {}
    }
    if (cfg.langMode === 'en' || cfg.langMode === 'bi' || cfg.langMode === 'cn') {
      state.lang = cfg.langMode;
    }
    if (typeof cfg.rate === 'number' && cfg.rate > 0) state.rate = cfg.rate;
    if (typeof cfg.loopSingle === 'boolean') state.loopSingle = cfg.loopSingle;
    if (Array.isArray(cfg.highlightWords)) state.highlightWords = cfg.highlightWords;
    if (Array.isArray(cfg.vocabWords)) state.vocabWords = cfg.vocabWords;
    if (typeof cfg.initialIndex === 'number') state.index = clampIndex(cfg.initialIndex);
    if (cfg.manifest) applyManifest(cfg.manifest);
    else {
      renderList();
      reflectChrome();
    }
  }

  async function loadFromQuery() {
    var q = new URLSearchParams(location.search);
    var manifestUrl = q.get('manifest');
    var demo = q.get('demo');
    if (q.get('lang') === 'en' || q.get('lang') === 'bi' || q.get('lang') === 'cn') {
      state.lang = q.get('lang');
    }
    if (manifestUrl) {
      var r = await fetch(manifestUrl);
      if (!r.ok) throw new Error('manifest fetch failed: ' + r.status);
      applyManifest(await r.json());
      return;
    }
    if (demo === '1' || demo === 'true' || !manifestUrl) {
      var sample = 'samples/demo-lesson.json';
      try {
        var sr = await fetch(sample);
        if (sr.ok) {
          applyManifest(await sr.json());
          return;
        }
      } catch (_) { /* fallthrough */ }
    }
    els.list.innerHTML = '<div class="empty">等待 App 注入 manifest…</div>';
  }

  function bind() {
    els.title = qs('#lessonTitle');
    els.sub = qs('#lessonSub');
    els.list = qs('#sentences');
    els.langSeg = qs('#langSeg');
    els.btnPrev = qs('#btnPrev');
    els.btnNext = qs('#btnNext');
    els.btnPlay = qs('#btnPlay');
    els.btnSpeed = qs('#btnSpeed');
    els.btnLoop = qs('#btnLoop');
    els.btnShadow = qs('#btnShadow');
    audio = qs('#player');

    els.langSeg.addEventListener('click', function (e) {
      var btn = e.target.closest('[data-mode]');
      if (!btn) return;
      state.lang = btn.dataset.mode;
      reflectChrome();
      postProgress();
    });

    els.list.addEventListener('click', function (e) {
      var node = e.target.closest('.sentence');
      if (!node) return;
      playIndex(Number(node.dataset.i) || 0);
    });

    els.btnPrev.addEventListener('click', function () { playIndex(state.index - 1); });
    els.btnNext.addEventListener('click', function () { playIndex(state.index + 1); });
    els.btnPlay.addEventListener('click', togglePlay);
    els.btnSpeed.addEventListener('click', function () {
      var i = SPEED_STEPS.indexOf(state.rate);
      state.rate = SPEED_STEPS[(i + 1) % SPEED_STEPS.length];
      try { audio.playbackRate = state.rate; } catch (_) {}
      reflectChrome();
      postProgress();
    });
    els.btnLoop.addEventListener('click', function () {
      state.loopSingle = !state.loopSingle;
      reflectChrome();
      postProgress();
    });
    els.btnShadow.addEventListener('click', function () {
      var s = currentSentence();
      if (!s || !global.AcquireNceBridge) return;
      pauseAll();
      global.AcquireNceBridge.requestShadow({
        lessonId: state.manifest && state.manifest.lessonId,
        index: state.index,
        sentenceId: s.id || String(state.index),
        en: s.en || s.text,
        cn: s.cn || s.translation,
      });
    });

    audio.addEventListener('ended', function () {
      if (state.mode === 'segments') onSentenceEnded(false);
    });
    audio.addEventListener('pause', function () {
      if (!audio.ended) setPlaying(false);
    });
    audio.addEventListener('play', function () { setPlaying(true); });
  }

  global.AcquireNcePlayer = {
    applyConfig: applyConfig,
    loadManifest: applyManifest,
    seekTo: function (i) { playIndex(i); },
    play: function () { playIndex(state.index); },
    pause: pauseAll,
    getState: function () {
      return {
        index: state.index,
        lang: state.lang,
        rate: state.rate,
        loopSingle: state.loopSingle,
        playing: state.playing,
        lessonId: state.manifest && state.manifest.lessonId,
      };
    },
  };

  document.addEventListener('DOMContentLoaded', function () {
    bind();
    reflectChrome();
    loadFromQuery().then(function () {
      if (global.AcquireNceBridge) {
        global.AcquireNceBridge.ready({
          version: 1,
          mode: state.mode,
          lessonId: state.manifest && state.manifest.lessonId,
        });
      }
    }).catch(function (err) {
      els.list.innerHTML = '<div class="error">' + escapeHtml(err && err.message || String(err)) + '</div>';
      if (global.AcquireNceBridge) global.AcquireNceBridge.error({ message: String(err) });
    });
  });
})(window);
