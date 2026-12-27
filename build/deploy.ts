import { quotePowerShellArg, quoteShellArg, quoteShellArgs } from "@/utils/shellQuote";

const release = "https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r3";
export function deployment(platform: string, input: string[]) {
  const args = [...input];
  if (!args.includes("--month-rotate")) args.push("--month-rotate","8");
  if (!args.includes("--disable-web-ssh")) args.push("--disable-web-ssh");
  if (!args.includes("--disable-auto-update")) args.push("--disable-auto-update");
  if (platform === "windows") {
    const url=quotePowerShellArg(release+"/install.ps1");
    return `$p = [IO.Path]::Combine($env:TEMP,[guid]::NewGuid().ToString()+'.ps1'); Invoke-WebRequest -UseBasicParsing -Uri ${url} -OutFile $p -ErrorAction Stop; & $p ${args.map(quotePowerShellArg).join(" ")}`;
  }
  const file = platform === "linux" ? "install.sh" : "install-agent.sh";
  const mode = platform === "linux" ? "agent" : platform === "macos" ? "macos" : "docker";
  const exec = platform === "macos" ? "sudo bash" : "bash";
  return `( f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL ${quoteShellArg(release+"/"+file)} -o "$f" && ${exec} "$f" ${mode} ${quoteShellArgs(args)} )`;
}
