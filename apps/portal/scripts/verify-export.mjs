// Verifies the static export in ./out (AB#926). Offline; reads files only.
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";

const out = path.resolve("out");
const failures = [];
const check = (ok, msg) => {
  console.log(`${ok ? "PASS" : "FAIL"} ${msg}`);
  if (!ok) failures.push(msg);
};

check(existsSync(path.join(out, "index.html")), "out/index.html exists");
const html = existsSync(path.join(out, "index.html")) ? readFileSync(path.join(out, "index.html"), "utf8") : "";
check(html.includes("Citizen Portal"), "index.html contains the portal heading");
check(html.includes("Market Square"), "index.html contains neighborhood sample data");
check(!/server\.js|_not-found\/page\.js\.nft/.test(html), "export is static HTML");

const cfgPath = path.join(out, "staticwebapp.config.json");
check(existsSync(cfgPath), "staticwebapp.config.json is copied into out/");
if (existsSync(cfgPath)) {
  const cfg = JSON.parse(readFileSync(cfgPath, "utf8"));
  const h = cfg.globalHeaders ?? {};
  for (const name of ["Content-Security-Policy", "X-Content-Type-Options", "X-Frame-Options", "Referrer-Policy", "Strict-Transport-Security"]) {
    check(Boolean(h[name]), `security header ${name} is set`);
  }
}

const all = html;
check(!/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i.test(all), "no GUIDs in exported HTML");

if (failures.length) {
  console.error(`verify-export: ${failures.length} failure(s)`);
  process.exit(1);
}
console.log("verify-export: all checks passed");
