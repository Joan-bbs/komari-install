import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const data = readFileSync(process.argv[2]).toString('latin1');
const base = 'https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r3';
for (const value of [base,"install.sh","install-agent.sh","install.ps1","--auto-discovery","--month-rotate","/api/clients/ip","IP Geolocation by DB-IP"]) {
  assert.ok(data.includes(value),value);
}
for (const value of ['komari-document.pages.dev','api.github.com/repos/komari-monitor','raw.githubusercontent.com/komari-monitor','ghcr.io/komari-monitor','ipinfo.io/%s/json','api.ipify.org','hyperos.mi.com/font-download']) {
  assert.ok(!data.includes(value),value);
}
console.log("R3 links verified");
