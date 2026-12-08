// Copies the Worker module into public/ so the static build can run the same
// API in the browser (see public/atlas-standalone.js).
import { readFileSync, writeFileSync } from "node:fs";

const source = readFileSync("scheduler/worker.js", "utf8");
const header = "// Generated from scheduler/worker.js by `npm run build:static`. Do not edit by hand.\n";
writeFileSync("public/atlas-api.js", header + source);
console.log("public/atlas-api.js updated from scheduler/worker.js");
