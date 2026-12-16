// The page and its AudioWorklet load this same file, including the fallback
// resampler. No blobs, external modules or microphone recordings are needed.
(() => {
  'use strict';

  const inputRate = 16000;
  const packetBytes = 640 * 2; // 40 ms, signed PCM16 little-endian.
  const processorName = 'mia-trial-input';

  class Packetizer {
    constructor(rate, send) {
      this.rate = rate;
      this.send = send;
      this.packet = new DataView(new ArrayBuffer(packetBytes));
      this.offset = this.weight = this.sum = 0;
    }

    // Integrate over each 16 kHz sample interval. Carry the fractional sample
    // and partial packet across render blocks, including on 44.1 kHz devices.
    push(samples) {
      for (let i = 0; i < samples.length; i++) {
        let left = inputRate;
        while (left > 0) {
          const take = Math.min(left, this.rate - this.weight);
          this.sum += samples[i] * take;
          this.weight += take;
          left -= take;
          if (this.weight < this.rate) continue;
          const value = Math.max(-1, Math.min(1, this.sum / this.rate));
          this.packet.setInt16(this.offset, Math.round(value * (value < 0 ? 32768 : 32767)), true);
          this.sum = this.weight = 0;
          this.offset += 2;
          if (this.offset === packetBytes) {
            this.send(this.packet.buffer);
            this.packet = new DataView(new ArrayBuffer(packetBytes));
            this.offset = 0;
          }
        }
      }
    }
  }

  if (typeof AudioWorkletProcessor !== 'undefined') {
    registerProcessor(processorName, class extends AudioWorkletProcessor {
      constructor() {
        super();
        this.pcm = new Packetizer(sampleRate, data => this.port.postMessage(data, [data]));
      }
      process(inputs) {
        if (inputs[0][0]) this.pcm.push(inputs[0][0]);
        return true; // Outputs stay silent. Never monitor the mic on the speaker.
      }
    });
    return;
  }

  const injected = document.querySelector('meta[name="mia-trial-ticket"]');
  const ticket = injected?.content;
  injected?.remove();
  let current;
  const stop = () => current?.finish();
  const stopTracks = stream => stream?.getTracks().forEach(track => track.stop());

  async function captureNode(context, send, fail) {
    if (context.audioWorklet && window.AudioWorkletNode) {
      try {
        await context.audioWorklet.addModule(new URL('./audio.js', location.href).href);
        const node = new AudioWorkletNode(context, processorName, {
          channelCount: 1, channelCountMode: 'explicit', outputChannelCount: [1],
        });
        node.port.onmessage = event => send(event.data);
        node.onprocessorerror = () => fail('麦克风处理异常，请重新接通。');
        return node;
      } catch {
        // Some mobile WebViews expose the API but cannot load a worklet.
      }
    }
    const pcm = new Packetizer(context.sampleRate, send);
    const node = context.createScriptProcessor(1024, 1, 1);
    node.onaudioprocess = event => {
      event.outputBuffer.getChannelData(0).fill(0);
      pcm.push(event.inputBuffer.getChannelData(0));
    };
    return node;
  }

  function speaker(context, emit) {
    const pending = new Set();
    let startAt = 0, endAt = 0, timer = 0, speaking = false;

    function signal(active) {
      if (speaking === active) return;
      speaking = active;
      emit({ type: 'speaking', active });
    }

    // Server-side generation can end well before local audio is audible.
    function sync() {
      timer = 0;
      const now = context.currentTime - (context.outputLatency || 0);
      if (now >= endAt) return signal(false);
      const delay = now < startAt ? startAt - now : endAt - now;
      timer = setTimeout(sync, Math.max(5, delay * 1000));
      if (now >= startAt) signal(true);
    }

    function play(bytes) {
      if (!bytes.byteLength) return;
      const pcm = new DataView(bytes);
      const buffer = context.createBuffer(1, pcm.byteLength / 2, 24000);
      const samples = buffer.getChannelData(0);
      for (let i = 0; i < samples.length; i++) {
        samples[i] = pcm.getInt16(i * 2, true) / 32768;
      }
      const node = context.createBufferSource();
      node.buffer = buffer;
      node.connect(context.destination);
      pending.add(node);
      node.onended = () => {
        node.disconnect();
        pending.delete(node);
      };
      // Keep successive chunks contiguous. Add a short jitter buffer only
      // when a new burst starts or the network has starved playback.
      if (endAt <= context.currentTime) startAt = endAt = context.currentTime + 0.05;
      node.start(endAt);
      endAt += buffer.duration;
      if (!timer) sync();
    }

    function clear() {
      clearTimeout(timer);
      timer = startAt = endAt = 0;
      for (const node of pending) {
        node.onended = null;
        node.stop();
        node.disconnect();
      }
      pending.clear();
      signal(false);
    }
    return { play, clear };
  }

  async function start({ onEvent, patient = false } = {}) {
    if (current) return false;
    let resolve;
    const connected = new Promise(done => { resolve = done; });
    const call = { finish };
    current = call;
    let context, stream, source, filter, input, output, socket, timeout;
    let ready = false;

    function emit(event) {
      try { onEvent?.(event); } catch { /* UI failures must not prevent cleanup. */ }
    }

    function finish(error) {
      if (current !== call) return;
      current = null;
      ready = false;
      clearTimeout(timeout);
      stopTracks(stream);
      source?.disconnect();
      filter?.disconnect();
      if (input) {
        if (input.port) {
          input.port.onmessage = null;
          input.port.close();
        } else {
          input.onaudioprocess = null;
        }
        input.disconnect();
      }
      output?.clear();
      if (socket) {
        socket.onmessage = socket.onerror = socket.onopen = socket.onclose = null;
        socket.close();
      }
      if (context) {
        context.onstatechange = null;
        context.close().catch(() => {});
      }
      resolve(false);
      if (error) emit({ type: 'error', text: error });
      emit({ type: 'closed' });
    }

    function send(data) {
      if (current !== call || !ready || socket.readyState !== WebSocket.OPEN) return;
      // Never submit a stale backlog of speech after a network stall.
      if (socket.bufferedAmount > 64000) return finish('上行网络拥堵，请重新接通。');
      try { socket.send(data); } catch { finish('连接已断开，请重新接通。'); }
    }

    function receive({ data }) {
      if (current !== call) return;
      try {
        if (typeof data !== 'string') {
          if (ready) output.play(data);
          return;
        }
        const event = JSON.parse(data);
        switch (event.type) {
          case 'error': return finish(event.text || '老师暂时无法接通。');
          case 'closed': return finish();
          case 'clear': output.clear(); break;
          case 'speaking': return; // Driven by actual playout above.
          case 'ready':
            if (ready) return;
            clearTimeout(timeout);
            source.connect(filter).connect(input).connect(context.destination);
            ready = true;
            resolve(true);
            break;
        }
        emit(event);
      } catch {
        finish('收到的通话数据异常，请重新接通。');
      }
    }

    async function begin() {
      if (document.hidden || navigator.userActivation?.isActive === false) {
        return finish('请在当前页面轻触接通按钮。');
      }
      if (!navigator.mediaDevices?.getUserMedia) {
        return finish('请在支持麦克风的 HTTPS 浏览器页面打开。');
      }
      // Both requests must start inside the click gesture on mobile. A late
      // permission grant after hang-up must stop its own stream immediately.
      context = new AudioContext({ latencyHint: 'interactive' });
      output = speaker(context, emit);
      const resume = context.resume();
      const mic = navigator.mediaDevices.getUserMedia({
        video: false,
        audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      }).then(media => {
        if (current !== call) return stopTracks(media);
        stream = media;
        for (const track of media.getAudioTracks()) {
          track.onended = () => finish('麦克风已断开，请检查设备。');
        }
      });
      const [, , processor] = await Promise.all([resume, mic, captureNode(context, send, finish)]);
      if (current !== call) return;
      input = processor;
      source = context.createMediaStreamSource(stream);
      filter = context.createBiquadFilter();
      filter.type = 'lowpass';
      filter.frequency.value = Math.min(7200, context.sampleRate * 0.45);
      context.onstatechange = () => {
        if (context.state !== 'running') finish('浏览器暂停了音频，请重新接通。');
      };
      const url = new URL('./call', location.href);
      url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
      socket = new WebSocket(url);
      socket.binaryType = 'arraybuffer';
      socket.onopen = () => {
        if (current !== call) return;
        const hello = { type: 'start', ticket };
        if (patient === true) hello.patient = true;
        socket.send(JSON.stringify(hello));
      };
      socket.onmessage = receive;
      socket.onerror = () => finish('连接失败，请检查网络。');
      socket.onclose = () => finish();
      timeout = setTimeout(() => finish('老师接通超时，请重试。'), 30000);
    }

    begin().catch(error => finish(error?.name === 'NotAllowedError'
      ? '未获得麦克风权限，请允许本页使用麦克风。'
      : '无法启动音频，请检查麦克风后重试。'));
    return connected;
  }

  window.MiaTrial = { start, stop };
  window.addEventListener('pagehide', stop);
  window.addEventListener('offline', stop);
  document.addEventListener('freeze', stop);
  document.addEventListener('visibilitychange', () => { if (document.hidden) stop(); });
})();
