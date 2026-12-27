"""Apply the R3 changes to clean, pinned source trees. Fail if an anchor changes."""
from pathlib import Path
import shutil, re, sys
ROOT = Path(__file__).resolve().parent.parent
repo = 'https://github.com/Joan-bbs/komari-install'
docs = repo + '/blob/main/docs/guide.md'
def replace(p, a, b, n=None):
    text=p.read_text()
    if not text.count(a) or (n is not None and text.count(a)!=n):
        raise ValueError(f'{p}: expected {a!r}')
    p.write_text(text.replace(a,b))

def span(p,a,b,body):
    text=p.read_text()
    i=text.index(a)
    j=text.index(b,i)
    p.write_text(text[:i]+body+text[j:])

def server():
    geo=Path('utils/geoip')
    shutil.copyfile(ROOT/'build/country.go',geo/'mmdb.go')
    for f in ('ipapi.go','geojs.go','ipinfo.go','geoip_test.go'):
        (geo/f).unlink()
    shutil.copyfile(ROOT/'build/country_test.go',geo/'geoip_test.go')
    p=geo/'geoip.go'
    span(p,'func InitGeoIp()', 'func GetGeoInfo(','''func InitGeoIp() {
    conf, err := config.GetMany(map[string]any{
        config.GeoIpEnabledKey: true, config.GeoIpProviderKey: "mmdb",
    })
    if err != nil { panic(err) }
    if !conf[config.GeoIpEnabledKey].(bool) || conf[config.GeoIpProviderKey] == "empty" {
        CurrentProvider = &EmptyProvider{}
        return
    }
    // Old configurations may contain an online provider. Never contact it.
    provider, err := NewMaxMindGeoIPService()
    if err != nil {
        slog.Error("Local country database unavailable", "error", err)
        CurrentProvider = &EmptyProvider{}
        return
    }
    CurrentProvider = provider
    slog.Info("Using local country database")
}

''')
    replace(Path('pkg/config/settings.go'),'default:"ipinfo"','default:"mmdb"')
    replace(Path('cmd/server.go'),'if event.IsChanged(config.GeoIpProviderKey) {','if event.IsChanged(config.GeoIpProviderKey) || event.IsChanged(config.GeoIpEnabledKey) {')
    p=Path('web/api/public/mjpeg.go')
    replace(p,'"archive/zip"','_ "embed"')
    for name in ['io','os','path/filepath']:
        replace(p,'\t"'+name+'"\n','')
    span(p,'\tfontURL','\t// 渲染参数','')
    span(p,'// loadFont 加载字体文件','\tparsedFont, err := opentype.Parse(fontData)','''//go:embed NotoSansSC.ttf
var fontData []byte

func loadFont() {
    fontMutex.Lock()
    defer fontMutex.Unlock()
    fontError = loadFontFromFile()
    fontReady = fontError == nil
}

func loadFontFromFile() error {
''')
    span(p,'// downloadFont 下载字体文件','func MjpegLiveHandler','')
    replace(Path('web/router/router.go'),'r.GET("/api/me",','''r.GET("/api/clients/ip", func(c *gin.Context) {
        // Never return node data, identifiers, request headers or credentials.
        c.Header("Cache-Control","no-store, private")
        c.String(200, "%s", c.ClientIP())
    })
    r.GET("/api/me",''')
    # Include attribution on frontend pages, including custom themes.
    p=Path('web/public/public.go')
    replace(p,'cfg[config.CustomBodyKey].(string)+"</body>"','cfg[config.CustomBodyKey].(string)+`<footer style="text-align:center;font-size:12px;padding:6px"><a href="https://db-ip.com" target="_blank" rel="noopener noreferrer">IP Geolocation by DB-IP</a></footer></body>`')
    # Persist no change to user data. The built-in default is always local.
def agent():
    ip=Path('monitoring/unit/ip.go')
    span(ip,'import (','func GetIPAddress()', (ROOT/'build/ip.inc').read_text())
    p=Path('cmd/root.go')
    span(p,'// 自动更新','go server.DoUploadBasicInfoWorks()', '')
    replace(p, 'if flags.ProtocolVersion == 0 {','''flags.DisableAutoUpdate = true
        flags.DisableWebSsh = true
        if flags.ProtocolVersion == 0 {''')
    replace(p, '"month-rotate", 0,','"month-rotate", 8,')
    p=Path('update/update.go')
    span(p,'func DoUpdateWorks()', 'func CheckAndUpdate()', '')
    p.write_text(p.read_text().split('func CheckAndUpdate()')[0].replace('komari-monitor/komari-agent','Joan-bbs/komari-install'))
    span(p,'import (','var (','''import (
    "strings"
    "github.com/blang/semver"
)

''')
    replace(Path('cmd/warn_windows.go'),'https://komari-document.pages.dev/faq/uninstall.html',docs+'#uninstall')
    replace(Path('cmd/autodiscovery.go'),'configPath, data, 0644','configPath, data, 0600')
    replace(Path('cmd/autodiscovery.go'),'// 获取程序运行目录','''if dir := os.Getenv("KOMARI_STATE_DIR"); dir != "" {
        return filepath.Join(dir, "auto-discovery.json")
    }
    // 获取程序运行目录''')
    p=Path('dnsresolver/resolver.go')
    span(p,'DNSServers = []string{','// CustomDNSServer','')
    span(p,'// 优先使用自定义 DNS 服务器','\n\t\t},','return d.DialContext(ctx, "udp", getCurrentDNSServer())')
    replace(p,'\t"log"\n','')
    p.write_text(p.read_text().replace('（并在失败时尝试内置列表作为兜底）',''))
    shutil.copyfile(ROOT/'build/ip_test.go',ip.parent/'panel_ip_test.go')

def web():
    admin=Path('src/pages/admin')
    p=admin/'index.tsx'
    span(p,'import {','import React,','import { deployment } from "@/utils/deploy";\n')
    for _ in range(2):
        span(p,'    let scriptFile = "install.sh";','    return finalCommand;', '    const finalCommand = deployment(selectedPlatform, args);\n')
    p=Path('src/components/admin/NodeTable/NodeFunction.tsx')
    replace(p,'import { quotePowerShellArg, quoteShellArgs } from "@/utils/shellQuote";','import { deployment } from "@/utils/deploy";')
    span(p,'    let finalCommand = "";','    return finalCommand;', '    const finalCommand = deployment(selectedPlatform, args);\n')
    shutil.copyfile(ROOT/'build/deploy.ts',Path('src/utils/deploy.ts'))
    for p in (admin/'index.tsx',p):
        text=p.read_text()
        # Fixed installation paths, service names, official TLS root, no third-party proxy.
        text=text.replace('disableWebSsh: false','disableWebSsh: true').replace('disableAutoUpdate: false','disableAutoUpdate: true')
        text=text.replace('placeholder="https://ghfast.top/"','placeholder="https://proxy.example.org/"')
        for option in ('disableWebSsh','disableAutoUpdate','ghproxy','dir','serviceName','ignoreUnsafeCert'):
            text=text.replace('checked={installOptions.'+option+'}', 'disabled checked={installOptions.'+option+'}')
        for option in ('enableGhproxy','enableCustomDir','enableCustomServiceName'):
            text=text.replace('checked={'+option+'}', 'disabled checked={'+option+'}')
        # Suppress the adjacent label's toggle as well as the disabled checkbox.
        def fixed_label(m):
            return m[1]+'<label className="text-sm font-normal opacity-70">'
        text=re.sub(r'(disabled checked=\{[^}]+\}.*?/>\s*)<label\b.*?\n\s*>',fixed_label,text,flags=re.S)
        for option in ['ghproxy','dir','serviceName']:
            text=text.replace('value={installOptions.'+option+'}', 'disabled value={installOptions.'+option+'}')
        p.write_text(text)
    p=Path('src/components/admin/AdminPanelBar.tsx')
    for line in ['  Button,\n','import Tips from "../ui/tips";\n','import { CircleFadingArrowUp } from "lucide-react";\n']:
        replace(p,line,'')
    span(p,'  // GitHub 最新发布信息','  const currentTheme','')
    span(p,'  // 规范化版本为','  // Handle responsive behavior','')
    span(p,'              {updateAvailable &&','              <label\n                className="text-sm text-muted-foreground self-end','')
    p=admin/'about.tsx'
    replace(p,'useState, useEffect','useState')
    replace(p,'const [markdown, setMarkdown] = useState("");','const markdown = '+__import__('json').dumps((ROOT/'docs/about.md').read_text(),ensure_ascii=False)+';')
    span(p,'  useEffect(() => {','  const open_source_licenses','')
    replace(p,'https://github.com/komari-monitor/komari/blob/main/README.md',repo+'/blob/main/README.md')
    p=admin/'settings/general.tsx'
    replace(p,'  SettingCardButton,\n','')
    replace(p,'defaultValue={settings.geo_ip_provider}', 'defaultValue={settings.geo_ip_provider === "empty" ? "empty" : "mmdb"}')
    span(p,'          { value: "mmdb",','        ]}', '          { value: "mmdb", label: "DB-IP Lite · Local" },\n')
    span(p,'      <SettingCardButton','      <SettingCardCollapse','')
    replace(Path('komari-theme.json'),'https://github.com/komari-monitor/komari-web',repo)
    replace(Path('src/components/NavBar.tsx'),'https://github.com/komari-monitor',repo)
    for p in Path('src').rglob('*'):
        if p.suffix not in ('.tsx','.json','.ts'):continue
        s=p.read_text()
        new=s.replace("https://komari-document.pages.dev/community/theme.html",docs+"#themes").replace("https://komari-document.pages.dev/install/agent-ad.html",docs+"#discovery").replace("https://komari-document.pages.dev/faq/notification-template.html",docs+"#notifications").replace('https://komari-document.pages.dev/',docs).replace('https://github.com/louislam/uptime-kuma/wiki/Reverse-Proxy-with-Cloudflare-Tunnel',docs+'#proxy')
        if new!=s:p.write_text(new)

if __name__=='__main__':
    {'agent':agent,'server':server,'web':web}[sys.argv[1]]()
