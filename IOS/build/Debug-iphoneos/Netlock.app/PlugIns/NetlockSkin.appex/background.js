const api = globalThis.browser || globalThis.chrome;

// Largest image the extension downloads for pixel checks. Bigger images are
// sampled by drawing the page image itself only when the page allows it.
const MAX_FETCH_BYTES = 3 * 1024 * 1024;

function toDataURL(blob) {
  return blob.arrayBuffer().then((buffer) => {
    const bytes = new Uint8Array(buffer);
    let binary = "";
    const chunk = 0x8000;
    for (let i = 0; i < bytes.length; i += chunk) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
    }
    return "data:" + (blob.type || "image/jpeg") + ";base64," + btoa(binary);
  });
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message || typeof message !== "object") return false;

  if (message.type === "state") {
    api.runtime.sendNativeMessage(
      "application.id",
      { type: "state" },
      (response) => {
        const lastError = api.runtime.lastError;
        if (lastError || !response) {
          sendResponse({ enabled: false });
        } else {
          sendResponse({ enabled: response.enabled !== false });
        }
      }
    );
    return true;
  }

  if (message.type === "fetch") {
    const url = typeof message.url === "string" ? message.url : "";
    if (!/^https?:/i.test(url)) {
      sendResponse({ error: "bad-url" });
      return false;
    }
    fetch(url, { credentials: "omit", cache: "force-cache" })
      .then((res) => {
        if (!res.ok) throw new Error("status " + res.status);
        return res.blob();
      })
      .then((blob) => {
        if (blob.size > MAX_FETCH_BYTES) throw new Error("too-big");
        if (!/^image\//i.test(blob.type)) throw new Error("not-image");
        return toDataURL(blob);
      })
      .then((dataUrl) => sendResponse({ dataUrl }))
      .catch((error) => sendResponse({ error: String(error && error.message || error) }));
    return true;
  }

  return false;
});
