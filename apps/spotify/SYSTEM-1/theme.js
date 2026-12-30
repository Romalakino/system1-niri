// SYSTEM-1: use the Noctalia mode when Spotify overrides prefers-color-scheme.
(() => {
  const base = new URL("user.css", document.baseURI);
  const marker = new URL("system1-mode.json", base);
  function setMode(mode) {
    if (!["light","dark"].includes(mode)) return;
    const sheet = [...document.styleSheets].find(s => s.href === base.href);
    if (!sheet) return;
    const rule = [...sheet.cssRules].find(r => r instanceof CSSMediaRule && r.cssRules[0]?.style?.getPropertyValue("--spice-main"));
    const target = mode === "light" ? "all" : "not all";
    if (rule && rule.media.mediaText !== target) rule.media.mediaText = target;
  }
  async function sync() {
    try {
      const response = await fetch(marker, {cache:"no-store"});
      if (response.ok) setMode(await response.json());
    } catch { /* Leave the native media query intact when the marker is absent. */ }
    finally { setTimeout(sync, document.hidden ? 10000 : 2000); }
  }
  sync();
})();
