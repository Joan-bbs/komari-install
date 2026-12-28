import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const data = readFileSync(process.argv[2]).toString('latin1');
const base = 'https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r4';
for (const value of [base,"install.sh","install-agent.sh","install.ps1","--auto-discovery","--month-rotate","--enable-web-ssh","--enable-auto-update","--install-ghproxy","--install-service-name","--install-dir","--ignore-unsafe-cert","/api/clients/ip","IP Geolocation by DB-IP"]) {
  assert.ok(data.includes(value),value);
}
for (const value of ['komari-document.pages.dev','api.github.com/repos/komari-monitor','raw.githubusercontent.com/komari-monitor','ghcr.io/komari-monitor','ipinfo.io/%s/json','api.ipify.org','hyperos.mi.com/font-download']) {
  assert.ok(!data.includes(value),value);
}
console.log("R4 links verified");
// Check the actual deployment helper's command for both states.
const body=readFileSync("build/deploy.ts","utf8").split("\n").slice(1).join("\n").replace("export function","function").replace("platform: string, input: string[]","platform, input");
const deployment=Function("quotePowerShellArg","quoteShellArg","quoteShellArgs",body+";return deployment")(x=>x,x=>x,x=>x.join(" "));
for (const platform of ["linux","macos","docker","windows"]) {
 const defaults=deployment(platform,["--disable-web-ssh","--disable-auto-update"]);
 assert.ok(defaults.includes("--month-rotate 1"));
 assert.ok(!defaults.includes("--enable-"));
 const opted=deployment(platform,["--month-rotate","0"]);
 assert.ok(opted.includes("--enable-web-ssh") && opted.includes("--enable-auto-update"));
 assert.ok(opted.includes("--month-rotate 0") && !opted.includes("--month-rotate 1"));
}
