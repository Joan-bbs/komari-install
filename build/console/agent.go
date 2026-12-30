package monitoring

import (
 "bytes"
 "crypto/sha256"
 "crypto/tls"
 "encoding/json"
 "fmt"
 "io"
 "log"
 "net/http"
 "os"
 "strings"
 "sync"
 "time"
 "github.com/komari-monitor/komari-agent/monitoring/netstatic"
)

type Policy struct{
 Day *int
 Interval *float64
 Include,Exclude,Mounts *string
 Revision string
 Adjust *struct{ID string;Period int64;Up,Down uint64}
}
type actual struct {
 Day int; Interval float64; Include,Exclude,Mounts,Build,Problem,Revision string
 SSHOff,UpdatesOff bool
 Up,Down uint64
 Period int64
}
type saved struct {
 Node string
 Plan Policy
 Applied string
 Period int64
 BaseUp,BaseDown,StartUp,StartDown uint64
}
var policyMu sync.Mutex
var local saved
var current actual
var lastRawUp,lastRawDown uint64
var Changed=make(chan struct{},1)
func liveLocked()actual{
 a:=current
 a.Build="1.2.13-R7"
 a.SSHOff=flags.DisableWebSsh;a.UpdatesOff=flags.DisableAutoUpdate
 a.Day=flags.MonthRotate;a.Interval=flags.Interval;a.Include=flags.IncludeNics;a.Exclude=flags.ExcludeNics;a.Mounts=flags.IncludeMountpoints
 p:=local.Plan
 if p.Day!=nil{a.Day=*p.Day}
 if p.Interval!=nil{a.Interval=*p.Interval}
 if p.Include!=nil{a.Include=*p.Include}
 if p.Exclude!=nil{a.Exclude=*p.Exclude}
 if p.Mounts!=nil{a.Mounts=*p.Mounts}
 a.Revision=p.Revision
 return a
}
func Active()actual{policyMu.Lock();defer policyMu.Unlock();return liveLocked()}
func Fault(err error){
 msg:="WebSocket 连接异常"
 if err!=nil{
 s:=strings.ToLower(err.Error())
 switch {
 case strings.Contains(s,"x509"):msg="面板证书验证失败"
 case strings.Contains(s,"timeout"):msg="连接超时"
 case strings.Contains(s,"401")||strings.Contains(s,"403"):msg="面板拒绝凭据"
 case strings.Contains(s,"no such host"):msg="域名解析失败"
 case strings.Contains(s,"refused"):msg="端口拒绝连接"
 }
 }
 policyMu.Lock();current.Problem=time.Now().Format("01-02 15:04")+" "+msg;policyMu.Unlock()
}
func shifted(v,base,start uint64)uint64{if v>=base{return v-base+start};return start}
func account(up,down uint64,period int64)(uint64,uint64){
 policyMu.Lock();defer policyMu.Unlock()
 lastRawUp=up;lastRawDown=down;current.Period=period
 if period>0 && local.Period==period && local.Applied!=""{
  up=shifted(up,local.BaseUp,local.StartUp);down=shifted(down,local.BaseDown,local.StartDown)
 }
 current.Up=up;current.Down=down
 return up,down
}
const planFile="joan-settings.json"
func savePlan(next saved)error{
 b,e:=json.Marshal(next);if e!=nil{return e}
 f,e:=os.CreateTemp(".",".joan-*");if e!=nil{return e}
 defer os.Remove(f.Name())
 _,e=f.Write(b);ce:=f.Close();if e!=nil{return e};if ce!=nil{return ce}
 return os.Rename(f.Name(),planFile)
}
func validPlan(p Policy)bool{
 if p.Day!=nil && (*p.Day<0||*p.Day>31){return false}
 if p.Interval!=nil && (*p.Interval<1||*p.Interval>300){return false}
 for _,x:=range []*string{p.Include,p.Exclude,p.Mounts}{if x!=nil && (len(*x)>512||strings.ContainsAny(*x,"\x00\n\r")){return false}}
 if p.Mounts!=nil{for _,path:=range strings.Split(*p.Mounts,";"){if strings.HasPrefix(path,"//")||strings.HasPrefix(path,"\\\\")||strings.Contains(path,".."){return false}}}
 return true
}
func applyPlan(p Policy)error{
 policyMu.Lock()
 if !validPlan(p){policyMu.Unlock();return fmt.Errorf("invalid panel preferences")}
 next:=local;next.Plan=p
 if a:=p.Adjust;a!=nil && a.ID!=next.Applied{
  if current.Period==0 && liveLocked().Day!=0{policyMu.Unlock();return nil}
  next.Applied=a.ID;next.Period=a.Period;next.BaseUp=lastRawUp;next.BaseDown=lastRawDown;next.StartUp=a.Up;next.StartDown=a.Down
 }
 if p.Adjust==nil{next.Applied=""}
 if p.Revision==local.Plan.Revision && local.Applied==next.Applied {policyMu.Unlock();return nil}
 if err:=savePlan(next);err!=nil{policyMu.Unlock();return err}
 local=next
 policyMu.Unlock()
 if Active().Day>0{
  if err:=netstatic.StartOrContinue();err!=nil{return err}
  nics,err:=InterfaceList();if err==nil{if err=netstatic.SetNewConfig(netstatic.NetStaticConfig{Nics:nics});err!=nil{return err}}
 }
 select{case Changed<-struct{}{}:default:}
 return nil
}
func StartPreferences(){
 id:=fmt.Sprintf("%x",sha256.Sum256([]byte(flags.Endpoint+"\n"+flags.Token)))
 policyMu.Lock()
 local.Node=id
 var cached saved
 if b,e:=os.ReadFile(planFile);e==nil && json.Unmarshal(b,&cached)==nil && cached.Node==id && validPlan(cached.Plan){local=cached}
 policyMu.Unlock()
 if Active().Day>0{
  if err:=netstatic.StartOrContinue();err==nil{if nics,e:=InterfaceList();e==nil{_ = netstatic.SetNewConfig(netstatic.NetStaticConfig{Nics:nics})}}
 }
 go func(){
  client:=http.Client{Timeout:10*time.Second,Transport:&http.Transport{TLSClientConfig:&tls.Config{InsecureSkipVerify:flags.IgnoreUnsafeCert}},CheckRedirect:func(*http.Request,[]*http.Request)error{return http.ErrUseLastResponse}}
  for{
   if e:=syncPreferences(&client);e!=nil{Fault(e)}
   time.Sleep(20*time.Second)
  }
 }()
}
func syncPreferences(client *http.Client)error{
 b,e:=json.Marshal(struct{actual; Token string `json:"token"`}{Active(),flags.Token});if e!=nil{return e}
 req,e:=http.NewRequest("POST",strings.TrimRight(flags.Endpoint,"/")+"/api/clients/joan",bytes.NewReader(b));if e!=nil{return e}
 req.Header.Set("Content-Type","application/json")
 if flags.CFAccessClientID!="" {req.Header.Set("CF-Access-Client-Id",flags.CFAccessClientID);req.Header.Set("CF-Access-Client-Secret",flags.CFAccessClientSecret)}
 res,e:=client.Do(req);if e!=nil{return e};defer res.Body.Close()
 if res.StatusCode==404{return nil}
 if res.StatusCode!=200{return fmt.Errorf("sync %d",res.StatusCode)}
 var p Policy
 if e=json.NewDecoder(io.LimitReader(res.Body,16384)).Decode(&p);e!=nil{return e}
 if e=applyPlan(p);e!=nil{log.Print("preferences: ",e)}
 return e
}
