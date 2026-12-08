// Used only by the browser-only bundle (public/atlas-api.js). A page with no
// server cannot sign anyone in, so auth is a no-op there and the workspace is
// the visitor's own browser storage.
export function createFreebuffAuth() {
  return {
    wrap: handler => handler,
    getUser: async () => null
  };
}

export function isSameOriginRequest() {
  return true;
}
