/* ATLAS API adapter
 *
 * Three ways this page can reach its API, tried in order:
 *   1. same-origin /api/*        -> the Worker is serving this page (Sites deployment)
 *   2. window.ATLAS_REMOTE_API   -> the shared Worker deployment (GitHub Pages build)
 *   3. the bundled Worker module -> browser-only mode, persisted in localStorage
 *
 * public/atlas-config.js points ATLAS_REMOTE_API at the deployed Worker, so the
 * static GitHub Pages build writes into the same shared database as the
 * deployed app instead of keeping data in one browser.
 */
(function () {
  "use strict";

  var API_PREFIX = "/api/";
  var REMOTE_API = String((window && window.ATLAS_REMOTE_API) || "").replace(/\/+$/, "");
  var STORAGE_KEY = "atlas-static-workspace-v1";
  var API_MODULE_URL = new URL("atlas-api.js", document.baseURI).href;

  if (!window.fetch) return;
  var nativeFetch = window.fetch.bind(window);
  var localApi = null;
  var localApiPromise = null;
  var modePromise = null;
  var mode = "unknown";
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

  function readLocalSnapshot() {
    try {
      var stored = localStorage.getItem(STORAGE_KEY);
      if (!stored) return null;
      var payload = JSON.parse(stored);
      return payload && payload.snapshot ? payload : null;
    } catch (error) {
      return null;
    }
  }

  /* ---------- browser-only mode ---------- */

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
    var payload = readLocalSnapshot();
    if (!payload) return Promise.resolve();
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

  /* ---------- remote (shared) mode ---------- */

  function remoteUrl(url) {
    return REMOTE_API + url.pathname.replace(/^\/api/, "") + url.search;
  }

  // A teacher opening the page for the first time gets the database that was
  // still only in this browser uploaded once, so the upgrade does not lose it.
  async function seedSharedWorkspace() {
    var flagKey = "atlas-seeded:" + REMOTE_API;
    var payload = readLocalSnapshot();
    try {
      if (localStorage.getItem(flagKey)) return;
      if (!payload) {
        localStorage.setItem(flagKey, "1");
        return;
      }
      var response = await nativeFetch(REMOTE_API + "/admin/import", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ snapshot: payload.snapshot, fileName: payload.fileName || "Browser workspace" })
      });
      if (!response.ok) return;
      localStorage.setItem(flagKey, "1");
    } catch (error) {
      console.warn("[ATLAS] The browser workspace could not be uploaded to the shared server:", error && error.message);
    }
  }

  /* ---------- mode detection ---------- */

  async function probe(url) {
    try {
      var response = await nativeFetch(url, { cache: "no-store" });
      if (!isJson(response)) return null;
      return await response.json().catch(function () { return {}; });
    } catch (error) {
      return null;
    }
  }

  function detectMode() {
    if (!modePromise) {
      modePromise = (async function () {
        var health = await probe(API_PREFIX + "health");
        if (health) {
          mode = "server";
          return mode;
        }
        if (REMOTE_API) {
          var remoteHealth = await probe(REMOTE_API + "/health");
          if (remoteHealth) {
            mode = "remote";
            if (remoteHealth.mode === "empty") await seedSharedWorkspace();
            return mode;
          }
        }
        mode = "local";
        return mode;
      })();
    }
    return modePromise;
  }

  window.fetch = function (input, init) {
    var url = apiUrl(input);
    if (!url) return nativeFetch(input, init);
    return detectMode().then(function (detected) {
      if (detected === "server") return nativeFetch(input, init);
      if (detected === "remote") return nativeFetch(remoteUrl(url), init);
      return localFetch(input, init, url);
    });
  };

  // Exposed for diagnostics and tests.
  Object.defineProperty(window, "ATLAS_API_MODE", {
    get: function () { return mode; }
  });
  Object.defineProperty(window, "ATLAS_STANDALONE", {
    get: function () { return mode === "local"; }
  });
})();
