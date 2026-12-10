// Builds both artifacts from the single Worker source:
//   dist/worker.js       - the deployed Worker (no login: every visitor is admin)
//   public/atlas-api.js  - the browser-only module used when no server answers
// The Worker no longer imports an auth SDK, so both bundles carry the same
// login-free code.
import { build } from "esbuild";

const banner = "// Generated from scheduler/worker.js by `npm run build:static`. Do not edit by hand.";

await build({
  entryPoints: ["scheduler/worker.js"],
  bundle: true,
  format: "esm",
  platform: "neutral",
  target: "es2022",
  outfile: "dist/worker.js",
  banner: { js: banner }
});

await build({
  entryPoints: ["scheduler/worker.js"],
  bundle: true,
  format: "esm",
  platform: "browser",
  target: "es2022",
  outfile: "public/atlas-api.js",
  banner: { js: banner }
});

console.log("built dist/worker.js and public/atlas-api.js");