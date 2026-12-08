/* ATLAS static-hosting adapter
 *
 * The workspace normally runs behind scheduler/worker.js, which serves /api/*.
 * When the same public/ folder is published on a static host (GitHub Pages),
 * there is no server, so every /api/* request would fail.
 *
 * This adapter keeps the app working there:
 *   1. it tries the real API first and only falls back when no JSON API answers;
 *   2. the fallback runs the very same Worker module (public/atlas-api.js) in
 *      the browser, so routes, validation and scheduling stay identical;
 *   3. the workspace is mirrored into localStorage, so an imported database,
 *      settings and edits survive a page reload.
 */
(function () {
  "use strict";

  var API_PREFIX = "/api/";
  var STORAGE_KEY = "atlas-static-workspace-v1";
  var API_MODULE_URL = new URL("atlas-api.js", document.baseURI).href;

  if (!window.fetch) return;
  var nativeFetch = window.fetch.bind(window);
  var localApi = null;
  var localApiPromise = null;
  var modePromise = null;
  var useLocalApi = false;
  var readyPromise = null;
  var persistTimer = null;

  function apiUrl(input) {
    try {
      var raw = typeof input === "string" ? input : (input && input.url) || String(input || "");
      var url = new URL(raw, location.href);
      if (url.origin !== location.origin) return null;
      if (url.pathname.indexOf(API_PREFIX) !== 0) return null;
      return url;
    } catch (error) {
      return null;
    }
  }

  function isJson(response) {
    var type = (response.headers.get("content-type") || "").toLowerCase();
    return type.indexOf("application/json") !== -1;
  }

  function loadApi() {
    if (!localApiPromise) {
      localApiPromise = import(API_MODULE_URL).then(function (mod) {
        localApi = (mod && mod.default) || mod;
        if (!localApi || typeof localApi.fetch !== "function") {
          throw new Error("The bundled ATLAS API module did not load");
        }
        return localApi;
      });
    }
    return localApiPromise;
  }

  function localRequest(url, method, headers, body) {
    var init = { method: method, headers: headers || {} };
    if (method !== "GET" && method !== "HEAD" && body != null) init.body = body;
    return new Request(url.href, init);
  }

  function restoreWorkspace(api) {
    var stored = null;
    try {
      stored = localStorage.getItem(STORAGE_KEY);
    } catch (error) {
      return Promise.resolve();
    }
    if (!stored) return Promise.resolve();
    var payload = null;
    try {
      payload = JSON.parse(stored);
    } catch (error) {
      return Promise.resolve();
    }
    if (!payload || !payload.snapshot) return Promise.resolve();
    var request = localRequest(
      new URL("/api/admin/import", location.origin),
      "POST",
      { "Content-Type": "application/json" },
      JSON.stringify({ snapshot: payload.snapshot, fileName: payload.fileName || "Browser workspace" })
    );
    return api.fetch(request, {}).then(function (response) {
      if (!response.ok) throw new Error("HTTP " + response.status);
    }).catch(function (error) {
      console.warn("[ATLAS] The saved browser workspace could not be restored:", error && error.message);
    });
  }

  function ensureWorkspace(api) {
    if (!readyPromise) readyPromise = restoreWorkspace(api);
    return readyPromise;
  }

  function persistWorkspace(api) {
    var request = localRequest(new URL("/api/admin/backup", location.origin), "GET");
    return api.fetch(request, {}).then(function (response) {
      return response.json();
    }).then(function (data) {
      var snapshot = data && data.snapshot;
      var records = snapshot
        ? (snapshot.subjects || []).length + (snapshot.teachers || []).length + (snapshot.sections || []).length
        : 0;
      try {
        if (!snapshot || !records) localStorage.removeItem(STORAGE_KEY);
        else localStorage.setItem(STORAGE_KEY, JSON.stringify({ savedAt: new Date().toISOString(), snapshot: snapshot }));
      } catch (error) {
        console.warn("[ATLAS] The browser workspace is too large to save locally:", error && error.message);
      }
    }).catch(function (error) {
      console.warn("[ATLAS] The browser workspace could not be saved:", error && error.message);
    });
  }

  function schedulePersist(api) {
    if (persistTimer) clearTimeout(persistTimer);
    persistTimer = setTimeout(function () {
      persistTimer = null;
      persistWorkspace(api);
    }, 300);
  }

  async function localFetch(input, init, url) {
    var api = await loadApi();
    await ensureWorkspace(api);
    var source = typeof input === "string" ? null : input;
    var method = ((init && init.method) || (source && source.method) || "GET").toUpperCase();
    var headers = (init && init.headers) || (source && source.headers) || {};
    var body = init && Object.prototype.hasOwnProperty.call(init, "body") ? init.body : undefined;
    var response = await api.fetch(localRequest(url, method, headers, body), {});
    if (method !== "GET" && method !== "HEAD" && url.pathname.indexOf("/api/schedule/") !== 0) {
      schedulePersist(api);
    }
    return response;
  }

  // One probe decides the mode for the whole page: a JSON answer means the
  // Worker is serving this build; anything else (a static host 404 page)
  // means the bundled API has to answer instead.
  function detectMode() {
    if (!modePromise) {
      modePromise = nativeFetch(API_PREFIX + "health", { cache: "no-store" }).then(function (response) {
        return isJson(response) ? "server" : "local";
      }, function () {
        return "local";
      }).then(function (mode) {
        useLocalApi = mode === "local";
        return mode;
      });
    }
    return modePromise;
  }

  window.fetch = function (input, init) {
    var url = apiUrl(input);
    if (!url) return nativeFetch(input, init);
    return detectMode().then(function (mode) {
      if (mode === "server") return nativeFetch(input, init);
      return localFetch(input, init, url);
    });
  };

  // Expose the mode so the page (and its tests) can tell which API is answering.
  Object.defineProperty(window, "ATLAS_STANDALONE", {
    get: function () { return useLocalApi; }
  });
})();
