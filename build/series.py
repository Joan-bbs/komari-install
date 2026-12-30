import re
from pathlib import Path as P
import shutil, sys
root=P(__file__).resolve().parent
def edit(path,a,b,n=-1):
 p=P(path);s=p.read_text();assert a in s,(path,a);p.write_text(s.replace(a,b,n))
def block(path,a,b,new):
 p=P(path);s=p.read_text();i=s.index(a);j=s.index(b,i);p.write_text(s[:i]+new+s[j:])
def agent():
 f='monitoring/netstatic/static.go'
 edit(f,'import (','import (\n "log"\n _ "time/tzdata"')
 edit(f,'60.0 * 10','60.0')
 edit(f,'if c.SaveInterval == 0','if c.SaveInterval <= 0 || c.SaveInterval > 60')
 edit(f,'mu.RLock()', 'mu.Lock()');edit(f,'mu.RUnlock()', 'mu.Unlock()')
 edit(f,'func StartOrContinue() error {','func StartOrContinue() error {\n mu.Lock(); defer mu.Unlock()')
 block(f,'func StartOrContinue() error {','// 读取历史','func StartOrContinue() error {\n mu.Lock(); defer mu.Unlock(); if running{return nil}\n')
 block(f,'func flushCacheLocked','// startGoroutinesLocked','''func flushCacheLocked(_ uint64) {
 // A sample is attributed to the local day on which the counter was read.
 for name,arr:=range staticCache{
  rows:=store.Interfaces[name]
  for _,d:=range arr{
   t:=time.Unix(int64(d.Timestamp),0)
   bucket:=uint64(time.Date(t.Year(),t.Month(),t.Day(),t.Hour(),t.Minute()/10*10,0,0,t.Location()).Unix())
   if len(rows)>0 && rows[len(rows)-1].Timestamp==bucket{
    rows[len(rows)-1].Tx+=d.Tx;rows[len(rows)-1].Rx+=d.Rx
   }else{ d.Timestamp=bucket;rows=append(rows,d) }
  }
  store.Interfaces[name]=rows
 }
 clear(staticCache)
}
''')
 block(f,'func startGoroutinesLocked()', '// GetNetStatic 获取','''func startGoroutinesLocked(){
 detect,save,stop:=detectTicker,saveTicker,stopCh
 go func(){
  for{
   select{
   case <-stop:return
   case <-detect.C:
    mu.Lock();if running && stop==stopCh {sampleOnceLocked()};mu.Unlock()
   case <-save.C:
    mu.Lock()
    if running && stop==stopCh {flushCacheLocked(nowUnix()); purgeExpiredLocked(); _=saveToFileLocked()}
    mu.Unlock()
   }
  }
 }()
}
''')
 block(f,'func saveToFileLocked()', 'func configOrDefault','''func saveToFileLocked() error {
 store.Config=configOrDefault(config)
 b,err:=json.Marshal(store);if err!=nil{return err}
 for i:=0;i<2;i++ {
  if err=writeAtomic(SaveFilePath,b);err==nil{return nil}
  log.Printf("traffic checkpoint failed: %v",err)
 }
 return err
}
func writeAtomic(path string,data []byte)error{
 dir:=filepath.Dir(path);if err:=os.MkdirAll(dir,0700);err!=nil{return err}
 f,err:=os.CreateTemp(dir,".traffic-*");if err!=nil{return err}
 defer os.Remove(f.Name())
 if _,err=f.Write(data);err==nil{err=f.Sync()}
 ce:=f.Close();if err!=nil{return err};if ce!=nil{return ce}
 if os.Link(path,path+".last.tmp")==nil{if os.Rename(path+".last.tmp",path+".last")!=nil{os.Remove(path+".last.tmp")}}
 return os.Rename(f.Name(),path)
}

''')
 block(f,'if len(data) == 0 {','store = ns','''var ns NetStatic
 if len(data)==0 || json.Unmarshal(data,&ns)!=nil {
  backup,e:=os.ReadFile(SaveFilePath+".last")
  if e!=nil || json.Unmarshal(backup,&ns)!=nil{return errors.New("invalid traffic data and no usable backup")}
  log.Print("restoring last valid traffic checkpoint")
  if e=os.Rename(SaveFilePath,SaveFilePath+".bad");e!=nil{return e}
  if e=writeAtomic(SaveFilePath,backup);e!=nil{return e}
 }
 ''')
 edit(f,'config = configOrDefault(ns.Config)','config = configOrDefault(ns.Config);store.Config=config')
 edit(f,'// 立即写盘\n\t_ = saveToFileLocked()', '// 立即写盘\n if err:=saveToFileLocked();err!=nil{return err}')
 edit(f,'lastCounters = map','lastCounters = map',1)
 edit(f,'// 最后一轮 flush','clear(lastCounters)\n // 最后一轮 flush')
 shutil.copy(root/'traffic_test.go',P(f).parent/'traffic_test.go')
 edit('cmd/root.go','if flags.MonthRotate != 0 {','if flags.MonthRotate != 0 {',1)
 edit('cmd/root.go','err := netstatic.StartOrContinue()', 'err := netstatic.StartOrContinue()',1)
 edit('cmd/root.go','if err != nil {\n\t\t\t\tlog.Println("Failed to start netstatic monitoring:", err)','if err != nil {\n log.Fatal("Failed to start netstatic monitoring: ",err)')
 edit('server/websocket.go','import (','import (\n jitter "math/rand/v2"')
 edit('server/websocket.go','time.Sleep(time.Duration(flags.ReconnectInterval) * time.Second)','delay:=min(60,max(1,flags.ReconnectInterval)*(1<<min(5,retry-1))); time.Sleep(time.Duration(delay)*time.Second+time.Duration(jitter.IntN(1000))*time.Millisecond)',1)
 edit('update/update.go','"crypto"', '"crypto"\n "github.com/komari-monitor/komari-agent/monitoring/netstatic"')
 edit('update/update.go','os.Exit(42)','if err:=netstatic.Stop();err!=nil{log.Print(err)};os.Exit(42)')
def web():
 for p in [P('src/pages/admin/index.tsx'),P('src/components/admin/NodeTable/NodeFunction.tsx')]:
  s=p.read_text().replace('http://${ghproxy}','https://${ghproxy}').replace('http://${installOptions.ghproxy}','https://${installOptions.ghproxy}')
  p.write_text(s)
if sys.argv[1]=='agent':agent()
if sys.argv[1]=='web':web()
if sys.argv[1]=='agent':
 edit('cmd/root.go','"log"','"log"\n "time"')
 edit('cmd/root.go','loadFromEnv() //','''zone:=os.Getenv("KOMARI_TZ");if zone==""{zone="Asia/Shanghai"}
        location,errTZ:=time.LoadLocation(zone);if errTZ!=nil{log.Fatal(errTZ)};time.Local=location
        loadFromEnv() //''')
if sys.argv[1]=='server':
 p='cmd/chpasswd.go'
 edit(p,'"os"','"os"\n "bufio"')
 edit(p,'cmd.Help()\n\t\t\treturn','reader:=bufio.NewScanner(os.Stdin);if !reader.Scan()||len(reader.Text())<12{cmd.Println("Invalid password");return}; NewPassword=reader.Text()')
 edit(p,'cmd.Println("Password changed successfully, new password:", NewPassword)','cmd.Println("Password changed successfully")')
if sys.argv[1]=='server':
 shutil.copy(root/'console/console.go','web/router/joan.go')
 f='web/router/router.go'
 edit(f,'registerPublicRoutes(r)','mountConsole(r)\n registerPublicRoutes(r)')
 edit(f,'"/api/login", public_api.Login','"/api/login",loginGate, public_api.Login')
 f='cmd/server.go'
 edit(f,'"syscall"','"syscall"\n "strings"')
 edit(f,'r := gin.New()','''r := gin.New()
 var trusted []string
 if raw:=os.Getenv("KOMARI_TRUSTED_PROXIES");raw!=""{for _,v:=range strings.Split(raw,","){trusted=append(trusted,strings.TrimSpace(v))}}
 if err:=r.SetTrustedProxies(trusted);err!=nil{log.Fatal("invalid KOMARI_TRUSTED_PROXIES: ",err)}
 r.Use(func(c *gin.Context){
   if c.Request.URL.Path=="/api/login"||c.Request.URL.Path=="/api/clients/joan"||c.Request.URL.Path=="/api/admin/joan"{c.Request.Body=http.MaxBytesReader(c.Writer,c.Request.Body,65536)}
   c.Next()
 })''')
 edit('utils/geoip/geoip.go','"unicode"','"unicode"\n "sync"')
 f='utils/geoip/geoip.go'
 edit(f,'var CurrentProvider','var geoMu sync.RWMutex\nvar CurrentProvider')
 for name in ['InitGeoIp()','UpdateDatabase() error','GetGeoInfo(ip net.IP) (*GeoInfo, error)']:
  lock='R' if name.startswith('Get') else ''
  edit(f,'func '+name+' {','func '+name+' {\n geoMu.'+lock+'Lock();defer geoMu.'+lock+'Unlock()')
 f='database/records/records.go'
 block(f,'func DeleteRecordBefore(', 'func GetRecordsByClientAndTime(','''func DeleteRecordBefore(before time.Time) error {
 return dbcore.GetDBInstance().Transaction(func(tx *gorm.DB) error {
 for _,table:=range []string{"records_long_term","gpu_records_long_term","gpu_records","records"}{
  if tx.Migrator().HasTable(table){if err:=tx.Exec("DELETE FROM "+table+" WHERE time < ?",before).Error;err!=nil{return err}}
 }
 return nil
 })
}

''')
if sys.argv[1]=='agent':
 f='monitoring/unit/net.go'
 shutil.copy(root/'console/agent.go','monitoring/unit/policy.go')
 shutil.copy(root/'console/agent_test.go','monitoring/unit/policy_test.go')
 edit(f,'includeNics := parseNics(flags.IncludeNics)','prefs:=Active();includeNics := parseNics(prefs.Include)')
 edit(f,'parseNics(flags.ExcludeNics)','parseNics(prefs.Exclude)')
 edit(f,'flags.MonthRotate','prefs.Day')
 edit(f,'// 对于实时速度','totalUp,totalDown=account(totalUp,totalDown,int64(resetDay))\n // 对于实时速度')
 edit(f,'// 如果没有设置月重置','account(0,0,0)\n // 如果没有设置月重置')
 edit('monitoring/unit/disk.go','flags.IncludeMountpoints','Active().Mounts')
 edit('cmd/root.go','go server.DoUploadBasicInfoWorks()', 'monitoring.StartPreferences()\n go server.DoUploadBasicInfoWorks()')
 f='server/websocket.go'
 edit(f,'"math"','"math"\n panel "github.com/komari-monitor/komari-agent/monitoring/unit"')
 edit(f,'flags.Interval-1','panel.Active().Interval-1')
 edit(f,'case <-dataTicker.C:', '''case <-panel.Changed:
              interval=math.Max(1,panel.Active().Interval-1)
              dataTicker.Reset(time.Duration(interval*float64(time.Second)))
              continue
        case <-dataTicker.C:''',1)
 edit(f,'log.Println("Failed to connect to WebSocket:", err)','panel.Fault(err);log.Println("WebSocket connection failed; retrying")')
 edit(f,'log.Println("WebSocket disconnected")','panel.Fault(nil);log.Println("WebSocket disconnected")')
 edit('server/basicInfo.go','update.CurrentVersion,','update.CurrentVersion+"-R7",')
if sys.argv[1]=='web':
 p=P('src/pages/admin/index.tsx')
 for f in ['Console.tsx','joan.css']:shutil.copy(root/'console'/f,p.parent/('JoanTools.tsx' if f=='Console.tsx' else f))
 edit(p,'import React,','import { JoanConsole, useRemembered } from "./JoanTools";\nimport React,',1)
 edit(p,'      {isEmpty ? (','      <JoanConsole />\n      {isEmpty ? (',1)
 for t in ['InstallOptions','AutoDiscoveryInstallOptions']:
  edit(p,'React.useState<'+t+'>({','useRemembered<'+t+'>("'+t+'",{')
 s=p.read_text()
 s=re.sub(r'(const \[(enable\w+), setEnable\w+\] =\s*)React.useState\((true|false)\)',r'\1useRemembered<boolean>("\2",\3)',s)
 p.write_text(s)
if sys.argv[1]=='server':
 # Query strings can contain long-lived credentials. Keep method/status/path only.
 edit('utils/log/gin.go','query := c.Request.URL.RawQuery','query := ""')
if sys.argv[1]=='agent':
 edit('server/websocket.go','case <-reportTicker.C:', '''case <-panel.Changed:
        interval=math.Max(1,panel.Active().Interval-1)
        reportTicker.Reset(time.Duration(interval*float64(time.Second)))
        continue
    case <-reportTicker.C:''',1)
