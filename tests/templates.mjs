// Exercise the real UI's shell quoting and both deployment command builders.
import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
import vm from "node:vm";
const bytes = readFileSync(process.argv[2]).toString("latin1");
const start = bytes.indexOf("La=/[\\s");
const stop = bytes.indexOf("function et(", start);
assert.ok(start > 0 && stop > start && stop - start < 500);
const quote = 'const ' + bytes.slice(start, stop);
const base = "https://raw.githubusercontent.com/Joan-bbs/komari-install/main/install.sh";
const official = "https://raw.githubusercontent.com/komari-monitor/komari-agent/refs/heads/main/install.";
for (const auto of [true,false]) {
  const begin = bytes.indexOf(auto ? 'let Z=(j&&O?' : 'let H=(f&&$?');
  const end = bytes.indexOf(auto ? 'return X}' : 'return Y}', begin);
  assert.ok(begin > 0 && end > begin && end - begin < 2000);
  const js = bytes.slice(begin,end);
  const build = (os,args,proxy=false) => vm.runInNewContext(quote+';const et=Ue;'+js+(auto?'X':'Y'),
    {r:os,a:os,u:args,T:args,j:proxy,f:proxy,O:proxy,$:proxy},{timeout:1000});
  const opt = auto?'--auto-discovery':'-t';
  const args = ["-e","https://monitor.example.org",opt,"testKey123456789","--month-rotate","8"];
  const command = build("linux",args);
  assert.equal(command,'curl -fsSL '+base+' -o /root/k125a.sh && bash /root/k125a.sh agent '+args.join(" "));
  assert.ok(build('linux',[...args,'--include-mountpoint','/;/data']).endsWith("'/;/data'"));
  assert.ok(build('linux',[...args,'--install-ghproxy','https://proxy.example.com'],true).includes('https://proxy.example.com/raw.githubusercontent.com/Joan-bbs/'));
  assert.ok(build("macos",args).includes(official+"sh"));
  assert.ok(build("windows",args).includes(official+"ps1"));
  assert.ok(build("docker",args).includes('ghcr.io/komari-monitor/komari-agent:latest'));
  console.log(command);
}
