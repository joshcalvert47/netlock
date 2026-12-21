(() => {
  const api = globalThis.browser || globalThis.chrome;
  if (!api || !api.runtime || !api.runtime.sendMessage) return;

  const MIN_NATURAL = 120;
  const MIN_DISPLAY = 72;
  const MIN_SKIN_RATIO = 0.015;
  const WORK_MAX = 480;
  const CHECK_MS = 1500;
  const TICK_MS = 1000;
  const CACHE_MAX = 150;

  let enabled = false;
  let checkingState = false;
  let scanning = false;

  // img element -> { overlay, src, patch }
  const covered = new WeakMap();
  // img element -> true while its pixels are being checked
  const pending = new WeakMap();
  // image URL -> { covered: boolean, patch?: string } | null
  const cache = new Map();
  const overlays = new Set();

  function isSkin(r, g, b) {
    const max = Math.max(r, g, b);
    const min = Math.min(r, g, b);
    const chroma = max - min;
    if (max < 25 || chroma < 8) return false;

    // YCbCr skin rule. It works for light and dark skin tones.
    const cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b;
    const cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b;
    const yccRule = cb >= 72 && cb <= 132 && cr >= 128 && cr <= 184;

    // RGB rule. It catches warm skin in bright light and with flash.
    const rgbRule =
      r > 60 && g > 30 && b > 15 &&
      r > g && r > b && chroma > 10 && r - g > 6;
    const brightRule =
      r > 220 && g > 190 && b > 150 &&
      r >= g && g >= b && r - b <= 80;

    // Hue and saturation rule. It rejects most grey, green and blue pixels.
    let hue;
    if (max === r) hue = ((g - b) / chroma) % 6;
    else if (max === g) hue = (b - r) / chroma + 2;
    else hue = (r - g) / chroma + 4;
    hue *= 60;
    if (hue < 0) hue += 360;
    const sat = chroma / max;
    const hsvRule = (hue <= 55 || hue >= 330) && sat >= 0.06 && sat <= 0.85;

    return (yccRule && hsvRule) || rgbRule || brightRule;
  }

  /// Removes tiny groups of pixels, such as noise and small background spots.
  function removeSmallComponents(mask, width, height) {
    const minArea = Math.max(20, Math.round(width * height * 0.0005));
    const visited = new Uint8Array(width * height);
    const keep = new Uint8Array(width * height);
    const stack = [];
    const group = [];
    for (let start = 0; start < mask.length; start += 1) {
      if (visited[start] || !mask[start]) continue;
      stack.length = 0;
      group.length = 0;
      stack.push(start);
      visited[start] = 1;
      while (stack.length) {
        const p = stack.pop();
        group.push(p);
        const x = p % width;
        const y = (p - x) / width;
        for (let dy = -1; dy <= 1; dy += 1) {
          const ny = y + dy;
          if (ny < 0 || ny >= height) continue;
          for (let dx = -1; dx <= 1; dx += 1) {
            const nx = x + dx;
            if (nx < 0 || nx >= width) continue;
            const q = ny * width + nx;
            if (mask[q] && !visited[q]) {
              visited[q] = 1;
              stack.push(q);
            }
          }
        }
      }
      if (group.length >= minArea) {
        for (let i = 0; i < group.length; i += 1) keep[group[i]] = 1;
      }
    }
    return keep;
  }

  /// Checks the image for skin and returns a transparent image that holds a
  /// solid opaque colour only where the skin is. Null means the pixels cannot be read.
  function analyseSource(source) {
    const sourceWidth = source.naturalWidth || source.width || 0;
    const sourceHeight = source.naturalHeight || source.height || 0;
    if (sourceWidth < 1 || sourceHeight < 1) return null;

    const scale = Math.min(1, WORK_MAX / Math.max(sourceWidth, sourceHeight));
    const width = Math.max(1, Math.round(sourceWidth * scale));
    const height = Math.max(1, Math.round(sourceHeight * scale));

    const canvas = document.createElement("canvas");
    canvas.width = width;
    canvas.height = height;
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    if (!ctx) return null;
    ctx.drawImage(source, 0, 0, width, height);

    let pixels;
    try {
      pixels = ctx.getImageData(0, 0, width, height).data;
    } catch (_) {
      return null; // canvas is tainted
    }

    const rawMask = new Uint8Array(width * height);
    let total = 0;
    for (let i = 0, p = 0; i < pixels.length; i += 4, p += 1) {
      if (pixels[i + 3] < 128) continue;
      total += 1;
      if (isSkin(pixels[i], pixels[i + 1], pixels[i + 2])) {
        rawMask[p] = 1;
      }
    }
    if (total < 100) return { covered: false };

    const mask = removeSmallComponents(rawMask, width, height);
    let skin = 0;
    for (let p = 0; p < mask.length; p += 1) skin += mask[p];
    if (skin < 24 || skin / total < MIN_SKIN_RATIO) {
      return { covered: false };
    }

    // Grow the mask so the skin border is fully covered.
    const grow = Math.max(1, Math.round(Math.min(width, height) * 0.018));
    const grown = new Uint8Array(width * height);
    for (let y = 0; y < height; y += 1) {
      for (let x = 0; x < width; x += 1) {
        if (!mask[y * width + x]) continue;
        const y0 = Math.max(0, y - grow);
        const y1 = Math.min(height - 1, y + grow);
        const x0 = Math.max(0, x - grow);
        const x1 = Math.min(width - 1, x + grow);
        for (let yy = y0; yy <= y1; yy += 1) {
          const row = yy * width;
          for (let xx = x0; xx <= x1; xx += 1) grown[row + xx] = 1;
        }
      }
    }

    const maskCanvas = document.createElement("canvas");
    maskCanvas.width = width;
    maskCanvas.height = height;
    const maskCtx = maskCanvas.getContext("2d");
    if (!maskCtx) return null;
    const maskImage = maskCtx.createImageData(width, height);
    for (let p = 0; p < grown.length; p += 1) {
      if (!grown[p]) continue;
      const i = p * 4;
      maskImage.data[i] = 255;
      maskImage.data[i + 1] = 255;
      maskImage.data[i + 2] = 255;
      maskImage.data[i + 3] = 255;
    }
    maskCtx.putImageData(maskImage, 0, 0);

    // Fill the skin area with solid opaque grey.
    const out = document.createElement("canvas");
    out.width = width;
    out.height = height;
    const outCtx = out.getContext("2d");
    if (!outCtx) return null;
    outCtx.fillStyle = "rgb(128,128,128)";
    outCtx.fillRect(0, 0, width, height);
    outCtx.globalCompositeOperation = "destination-in";
    outCtx.drawImage(maskCanvas, 0, 0);

    let patch;
    try {
      patch = out.toDataURL("image/png");
    } catch (_) {
      return null;
    }
    if (!patch) return null;
    return { covered: true, patch };
  }

  function loadImage(url) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      img.decoding = "async";
      img.onload = () => resolve(img);
      img.onerror = () => reject(new Error("load failed"));
      img.src = url;
    });
  }

  async function analyse(img) {
    const fromElement = analyseSource(img);
    if (fromElement) return fromElement;

    const url = img.currentSrc || img.src || "";
    if (!url || !/^https?:/i.test(url)) return null;
    const viaBackground = await new Promise((resolve) => {
      api.runtime.sendMessage({ type: "fetch", url }, (response) => {
        void (api.runtime.lastError);
        resolve(response && response.dataUrl ? response.dataUrl : null);
      });
    });
    if (!viaBackground) return null;
    try {
      const loaded = await loadImage(viaBackground);
      return analyseSource(loaded);
    } catch (_) {
      return null;
    }
  }

  function isVisible(img) {
    const rect = img.getBoundingClientRect();
    if (rect.width < MIN_DISPLAY || rect.height < MIN_DISPLAY) return false;
    const margin = 600;
    return (
      rect.bottom > -margin &&
      rect.top < window.innerHeight + margin &&
      rect.right > -margin &&
      rect.left < window.innerWidth + margin
    );
  }

  function removeOverlay(img) {
    const entry = covered.get(img);
    if (!entry) return;
    entry.overlay.remove();
    overlays.delete(entry.overlay);
    covered.delete(img);
  }

  function backgroundSize(img) {
    const fit = getComputedStyle(img).objectFit;
    if (fit === "cover") return "cover";
    if (fit === "contain" || fit === "scale-down") return "contain";
    return "100% 100%";
  }

  function addOverlay(img, patch) {
    const overlay = document.createElement("div");
    overlay.setAttribute("data-netlock-skin", "1");
    overlay.style.position = "absolute";
    overlay.style.pointerEvents = "none";
    overlay.style.zIndex = "2147483646";
    overlay.style.backgroundImage = 'url("' + patch + '")';
    overlay.style.backgroundRepeat = "no-repeat";
    overlay.style.backgroundPosition = "center";
    overlay.style.backgroundSize = backgroundSize(img);
    overlay.style.margin = "0";
    overlay.style.padding = "0";
    overlay.style.border = "0";
    overlay.style.boxShadow = "none";
    (document.body || document.documentElement).appendChild(overlay);
    overlays.add(overlay);
    covered.set(img, { overlay, src: img.currentSrc || img.src, patch });
    positionOverlay(img);
  }

  /// Page position of a viewport rect, relative to the overlay's body parent.
  function pagePoint(rect) {
    const body = document.body || document.documentElement;
    if (getComputedStyle(body).position === "static") {
      return { x: rect.left + window.scrollX, y: rect.top + window.scrollY };
    }
    const bodyRect = body.getBoundingClientRect();
    return {
      x: rect.left - bodyRect.left - body.clientLeft,
      y: rect.top - bodyRect.top - body.clientTop
    };
  }

  function positionOverlay(img) {
    const entry = covered.get(img);
    if (!entry) return;
    if (!img.isConnected) {
      removeOverlay(img);
      return;
    }
    const rect = img.getBoundingClientRect();
    if (rect.width < 1 || rect.height < 1) {
      entry.overlay.style.display = "none";
      return;
    }
    const point = pagePoint(rect);
    entry.overlay.style.display = "block";
    entry.overlay.style.left = point.x + "px";
    entry.overlay.style.top = point.y + "px";
    entry.overlay.style.width = rect.width + "px";
    entry.overlay.style.height = rect.height + "px";
  }

  function srcKey(img) {
    return img.currentSrc || img.src || "";
  }

  function remember(url, result) {
    if (cache.size >= CACHE_MAX) cache.clear();
    cache.set(url, result);
  }

  async function checkImage(img) {
    if (!enabled || pending.has(img)) return;
    const url = srcKey(img);
    if (!url) return;
    if (img.naturalWidth < MIN_NATURAL || img.naturalHeight < MIN_NATURAL) return;
    if (!isVisible(img)) return;

    if (cache.has(url)) {
      const result = cache.get(url);
      if (result && result.covered && result.patch) {
        const current = covered.get(img);
        if (!current || current.src !== url) {
          if (current) removeOverlay(img);
          addOverlay(img, result.patch);
        }
      } else {
        removeOverlay(img);
      }
      return;
    }

    pending.set(img, true);
    try {
      const result = await analyse(img);
      remember(url, result);
      if (!enabled) return;
      if (result && result.covered && result.patch) {
        const current = covered.get(img);
        if (!current || current.src !== url) {
          if (current) removeOverlay(img);
          addOverlay(img, result.patch);
        }
      } else {
        removeOverlay(img);
      }
    } catch (_) {
      remember(url, null);
    } finally {
      pending.delete(img);
    }
  }

  function scan() {
    if (!enabled || scanning) return;
    scanning = true;
    try {
      const images = document.images;
      for (let i = 0; i < images.length; i += 1) {
        checkImage(images[i]);
      }
    } finally {
      scanning = false;
    }
  }

  function repositionAll() {
    if (!enabled) return;
    const images = document.images;
    for (let i = 0; i < images.length; i += 1) {
      if (covered.has(images[i])) positionOverlay(images[i]);
    }
  }

  function clearAll() {
    const images = document.images;
    for (let i = 0; i < images.length; i += 1) removeOverlay(images[i]);
    for (const overlay of overlays) overlay.remove();
    overlays.clear();
  }

  function refreshState() {
    if (checkingState) return;
    checkingState = true;
    try {
      api.runtime.sendMessage({ type: "state" }, (response) => {
        void (api.runtime.lastError);
        checkingState = false;
        const next = !!(response && response.enabled);
        if (next === enabled) return;
        enabled = next;
        if (enabled) {
          scan();
        } else {
          clearAll();
        }
      });
    } catch (_) {
      checkingState = false;
    }
  }

  // Overlays scroll with the page, so no scroll handler is needed.
  window.addEventListener("resize", repositionAll, { passive: true });
  window.addEventListener("orientationchange", repositionAll, { passive: true });
  window.addEventListener("load", repositionAll, { passive: true });

  const observer = new MutationObserver(() => {
    if (enabled) scan();
  });
  const startObserver = () => {
    const root = document.body || document.documentElement;
    if (root) observer.observe(root, { childList: true, subtree: true });
  };
  if (document.body) startObserver();
  else document.addEventListener("DOMContentLoaded", startObserver, { once: true });

  refreshState();
  setInterval(refreshState, CHECK_MS);
  setInterval(scan, CHECK_MS);
  setInterval(repositionAll, TICK_MS);
})();
