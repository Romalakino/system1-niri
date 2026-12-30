// spotify-island-bridge.js — отдаёт текст песни и часы воспроизведения из самого
// Spotify плагину Noctalia «spotify-island».
//
// Spotify отдаёт color-lyrics с разбивкой по словам/слогам (syllables) и общий
// offset, а Player.getProgress() — ту же позицию, что использует UI Spotify,
// поэтому текст идёт 1:1, без дрейфа MPRIS.
//
// Установка:
//   cp .../spotify-island-bridge.js ~/.config/spicetify/Extensions/
//   spicetify config extensions spotify-island-bridge.js && spicetify apply

(() => {
  const LYRICS_ENDPOINT = "http://127.0.0.1:8770/lyrics";
  const PLAYBACK_ENDPOINT = "http://127.0.0.1:8770/playback";
  const REFRESH_MS = 60000;
  const PLAYBACK_MS = 100;

  const ready = () =>
    typeof Spicetify !== "undefined" &&
    Spicetify.Player &&
    Spicetify.Player.data &&
    Spicetify.CosmosAsync;

  function currentId() {
    const uri = (Spicetify.Player.data?.item?.uri || "");
    const m = uri.match(/^spotify:track:([A-Za-z0-9]+)$/);
    return m ? m[1] : null;
  }

  function normalize(id, item, raw) {
    const lyrics = raw?.lyrics || {};
    const out = {
      id,
      title: item?.name || "",
      artist: (item?.artists || []).map((a) => a.name).join(", "),
      syncType: lyrics.syncType || "UNSYNCED",
      offset: Number(lyrics.offset || 0),
      lines: [],
      at: Date.now(),
    };

    const arr = lyrics.lines || [];
    for (let i = 0; i < arr.length; i++) {
      const line = arr[i];
      const t0 = Number(line.startTimeMs || 0);
      const t1 = arr[i + 1] ? Number(arr[i + 1].startTimeMs || 0) : t0 + 5000;
      const text = line.words || "";

      const words = [];
      let cursor = 0;
      for (const syl of line.syllables || []) {
        const n = Number(syl.numChars || 0);
        const part = text.slice(cursor, cursor + n);
        cursor += n;
        const st = Number(syl.startTimeMs || t0);
        const en = Number(syl.endTimeMs || 0);
        if (part.trim() !== "") {
          words.push({ t0: st, t1: en || 0, text: part });
        }
      }

      out.lines.push({ t0, t1, text, words });
    }

    // Если клиент не дал слогов, оставляем слова без таймингов — плагин сам
    // распределит время строки по словам.
    if (out.lines.length && out.lines.every((l) => l.words.length === 0)) {
      for (const l of out.lines) {
        l.words = l.text
          .split(/\s+/)
          .filter(Boolean)
          .map((w) => ({ t0: l.t0, t1: l.t1, text: w }));
      }
    }

    return out;
  }

  async function post(url, payload) {
    try {
      await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  let lastId = null;
  let lastAt = 0;
  let busy = false;

  async function lyricsTick() {
    if (!ready()) {
      setTimeout(lyricsTick, 1500);
      return;
    }

    const id = currentId();
    if (id && !busy && (id !== lastId || Date.now() - lastAt > REFRESH_MS)) {
      busy = true;
      lastId = id;
      lastAt = Date.now();
      const item = Spicetify.Player.data.item;
      try {
        const raw = await Spicetify.CosmosAsync.get(
          "https://spclient.wg.spotify.com/color-lyrics/v2/track/" +
            id +
            "?format=json&vocalRemoval=false&market=from_token"
        );
        await post(LYRICS_ENDPOINT, normalize(id, item, raw));
        console.log("[spotify-island-bridge] lyrics sent for", id);
      } catch (err) {
        console.warn("[spotify-island-bridge] no lyrics for", id, err);
        await post(LYRICS_ENDPOINT, {
          id,
          title: item?.name || "",
          artist: "",
          error: String(err),
          at: Date.now(),
        });
      } finally {
        busy = false;
      }
    }

    setTimeout(lyricsTick, 1500);
  }

  function playbackTick() {
    try {
      if (ready()) {
        const id = currentId();
        if (id && typeof Spicetify.Player.getProgress === "function") {
          post(PLAYBACK_ENDPOINT, {
            id,
            position: Number(Spicetify.Player.getProgress() || 0),
            duration: Number(Spicetify.Player.getDuration?.() || 0),
            paused: Spicetify.Player.isPlaying?.() === false,
            at: Date.now(),
          });
        }
      }
    } catch (_) {
      // Spotify ещё не готов — следующий тик
    }
  }

  lyricsTick();
  setInterval(playbackTick, PLAYBACK_MS);
})();
