(function () {
  const MAGIC = [0x43, 0x46, 0x41, 0x44]; // CFAD
  const HEADER_SIZE = 20;
  const canvas = document.getElementById("video");
  const fallback = document.getElementById("video-fallback");
  const startBtn = document.getElementById("start");
  const recordBtn = document.getElementById("record");
  const statusEl = document.getElementById("status");
  const livePill = document.getElementById("live-pill");
  const audioPill = document.getElementById("audio-pill");
  const placeholder = document.getElementById("placeholder");
  const ctx = canvas.getContext("2d");

  let audioCtx = null;
  let nextPlayTime = 0;
  let started = false;
  let recording = false;
  let recordBusy = false;
  let sampleRate = 16000;
  let latestVideoTs = 0;
  let latestAudioTs = 0;
  let framesDrawn = 0;

  function setStatus(text) {
    statusEl.textContent = text;
  }

  function setLive(on) {
    livePill.textContent = on ? "Live" : "Standby";
    livePill.classList.toggle("live", on);
  }

  function setRecording(on) {
    recording = !!on;
    recordBtn.textContent = recording ? "Stop recording" : "Record";
    recordBtn.classList.toggle("recording", recording);
    recordBtn.hidden = !started;
  }

  async function refreshRecording() {
    try {
      const response = await fetch("/recordings", { cache: "no-store" });
      if (!response.ok) {
        return;
      }
      const data = await response.json();
      setRecording(data.recording);
    } catch (_err) {
      // The live view can keep watching if the recorder status is late.
    }
  }

  async function toggleRecord() {
    if (!started || recordBusy) {
      return;
    }
    recordBusy = true;
    recordBtn.disabled = true;
    try {
      const path = recording ? "/recordings/stop" : "/recordings/start";
      const response = await fetch(path, { method: "POST", cache: "no-store" });
      const data = await response.json();
      if (!response.ok || data.ok === false) {
        setStatus(data.error || "Recording failed");
      }
      await refreshRecording();
    } catch (_err) {
      setStatus("Recording failed");
    } finally {
      recordBusy = false;
      recordBtn.disabled = false;
    }
  }

  function headerComplete(bytes) {
    if (bytes.length < HEADER_SIZE) {
      return false;
    }
    return (
      bytes[0] === MAGIC[0] &&
      bytes[1] === MAGIC[1] &&
      bytes[2] === MAGIC[2] &&
      bytes[3] === MAGIC[3]
    );
  }

  function readHeader(bytes) {
    const view = new DataView(bytes.buffer, bytes.byteOffset, HEADER_SIZE);
    return {
      seq: view.getUint32(4, true),
      timestamp: view.getFloat64(8, true),
      length: view.getUint32(16, true),
    };
  }

  function pcmToFloat32(payload) {
    const samples = new Int16Array(payload.buffer, payload.byteOffset, payload.byteLength / 2);
    const out = new Float32Array(samples.length);
    for (let i = 0; i < samples.length; i += 1) {
      out[i] = samples[i] / 32768;
    }
    return out;
  }

  function playChunk(payload, timestamp) {
    if (!audioCtx) {
      return;
    }
    const floats = pcmToFloat32(payload);
    if (!floats.length) {
      return;
    }
    const buffer = audioCtx.createBuffer(1, floats.length, sampleRate);
    buffer.copyToChannel(floats, 0);
    const source = audioCtx.createBufferSource();
    source.buffer = buffer;
    source.connect(audioCtx.destination);

    const now = audioCtx.currentTime;
    if (nextPlayTime < now + 0.04) {
      nextPlayTime = now + 0.08;
    }

    const skew = latestVideoTs && timestamp ? timestamp - latestVideoTs : 0;
    if (skew > 0.25) {
      nextPlayTime += Math.min(skew, 0.2);
    } else if (skew < -0.35) {
      return;
    }

    source.start(nextPlayTime);
    nextPlayTime += buffer.duration;
    latestAudioTs = timestamp;
  }

  function drawJpeg(bytes) {
    const blob = new Blob([bytes], { type: "image/jpeg" });
    const url = URL.createObjectURL(blob);
    const image = new Image();
    image.onload = function () {
      if (canvas.width !== image.width || canvas.height !== image.height) {
        canvas.width = image.width;
        canvas.height = image.height;
      }
      ctx.drawImage(image, 0, 0);
      URL.revokeObjectURL(url);
      framesDrawn += 1;
      placeholder.hidden = true;
      setLive(true);
    };
    image.onerror = function () {
      URL.revokeObjectURL(url);
    };
    image.src = url;
  }

  function findJpeg(buffer) {
    let start = -1;
    for (let i = 0; i < buffer.length - 1; i += 1) {
      if (buffer[i] === 0xff && buffer[i + 1] === 0xd8) {
        start = i;
        break;
      }
    }
    if (start < 0) {
      return null;
    }
    for (let i = start + 2; i < buffer.length - 1; i += 1) {
      if (buffer[i] === 0xff && buffer[i + 1] === 0xd9) {
        return { start: start, end: i + 2 };
      }
    }
    return null;
  }

  async function pumpVideo() {
    const response = await fetch("/video?ts=" + Date.now(), { cache: "no-store" });
    if (!response.ok || !response.body) {
      fallback.hidden = false;
      fallback.src = "/video";
      throw new Error("video stream failed");
    }
    const reader = response.body.getReader();
    let pending = new Uint8Array(0);
    while (true) {
      const result = await reader.read();
      if (result.done) {
        break;
      }
      const merged = new Uint8Array(pending.length + result.value.length);
      merged.set(pending, 0);
      merged.set(result.value, pending.length);
      pending = merged;
      while (true) {
        const jpeg = findJpeg(pending);
        if (!jpeg) {
          if (pending.length > 2_000_000) {
            pending = pending.slice(-1024);
          }
          break;
        }
        drawJpeg(pending.slice(jpeg.start, jpeg.end));
        pending = pending.slice(jpeg.end);
      }
    }
  }

  async function pumpAudio() {
    const response = await fetch("/audio", { cache: "no-store" });
    if (!response.ok || !response.body) {
      throw new Error("audio stream failed");
    }
    const rateHeader = response.headers.get("X-Sample-Rate");
    if (rateHeader) {
      sampleRate = parseInt(rateHeader, 10) || sampleRate;
    }

    const reader = response.body.getReader();
    let pending = new Uint8Array(0);

    while (true) {
      const result = await reader.read();
      if (result.done) {
        break;
      }
      const chunk = result.value;
      const merged = new Uint8Array(pending.length + chunk.length);
      merged.set(pending, 0);
      merged.set(chunk, pending.length);
      pending = merged;

      while (pending.length >= HEADER_SIZE) {
        if (!headerComplete(pending)) {
          pending = pending.slice(1);
          continue;
        }
        const header = readHeader(pending);
        const frameEnd = HEADER_SIZE + header.length;
        if (pending.length < frameEnd) {
          break;
        }
        const payload = pending.slice(HEADER_SIZE, frameEnd);
        pending = pending.slice(frameEnd);
        playChunk(payload, header.timestamp);
      }
    }
  }

  async function pollSync() {
    while (started) {
      try {
        const response = await fetch("/sync", { cache: "no-store" });
        if (response.ok) {
          const data = await response.json();
          latestVideoTs = Number(data.video_ts) || latestVideoTs;
          if (data.sample_rate) {
            sampleRate = Number(data.sample_rate) || sampleRate;
          }
          const drift = latestAudioTs && latestVideoTs ? latestAudioTs - latestVideoTs : 0;
          const watching = framesDrawn
            ? "Watching live  ·  sync " + Math.abs(drift).toFixed(2) + "s"
            : "Connecting camera";
          setStatus(recording ? watching + "  ·  recording" : watching);
          refreshRecording();
        }
      } catch (_err) {
        setStatus("Reconnecting");
      }
      await new Promise(function (resolve) {
        setTimeout(resolve, 500);
      });
    }
  }

  async function startLive() {
    if (started) {
      return;
    }
    started = true;
    startBtn.disabled = true;
    startBtn.textContent = "Live";
    setStatus("Starting live view");
    audioPill.textContent = "Audio on";
    audioPill.classList.remove("muted");

    const AudioContextClass = window.AudioContext || window.webkitAudioContext;
    audioCtx = new AudioContextClass();
    if (audioCtx.state === "suspended") {
      await audioCtx.resume();
    }
    nextPlayTime = audioCtx.currentTime + 0.12;

    setRecording(false);
    refreshRecording();
    pollSync();
    pumpVideo().catch(function () {
      setStatus("Camera stream ended");
      setLive(false);
    });
    try {
      await pumpAudio();
    } catch (err) {
      setStatus("Audio stream ended");
      audioPill.textContent = "Audio off";
      startBtn.disabled = false;
      startBtn.textContent = "Start live view";
      started = false;
      recordBtn.hidden = true;
    }
  }

  startBtn.addEventListener("click", function () {
    startLive();
  });
  recordBtn.addEventListener("click", function () {
    toggleRecord();
  });
})();
