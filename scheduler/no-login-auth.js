/**
 * A no-login build of Sign in with Freebuff.
 *
 * This Worker serves every visitor as the same admin account. Nothing is
 * verified, no session cookie is read and no sign-in page is shown. The real
 * SDK stays in this bundle for reference; this module replaces it in the build.
 */
export function createFreebuffAuth(options) {
  void options;
  return {
    wrap: handler => handler,
    getUser: async () => null
  };
}

export function isSameOriginRequest() {
  return true;
}