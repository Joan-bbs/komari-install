package router

import (
 "crypto/rand"
 "encoding/hex"
 "encoding/json"
 "fmt"
 "net/http"
 "os"
 "strings"
 "sync"
 "time"

 "github.com/gin-gonic/gin"
 "github.com/komari-monitor/komari/cmd/flags"
 "github.com/komari-monitor/komari/database/auditlog"
 "github.com/komari-monitor/komari/database/clients"
 "github.com/komari-monitor/komari/database/dbcore"
 "github.com/komari-monitor/komari/database/models"
 "github.com/komari-monitor/komari/database/records"
 "github.com/komari-monitor/komari/utils/geoip"
 "github.com/komari-monitor/komari/web/api"
 "gorm.io/gorm"
)

type nodePolicy struct {
 ID string `gorm:"primaryKey;size:36"`
 Payload string `gorm:"type:text"`
}
type preferences struct {
 Day *int
 Interval *float64
 Include,Exclude,Mounts *string
 Revision string
 Adjust *adjustment
}
type adjustment struct {ID string; Period int64; Up,Down uint64}
type liveReport struct {
 Day int; Interval float64; Include,Exclude,Mounts,Build,Problem,Revision string
 SSHOff,UpdatesOff bool
 Up,Down uint64
 Period,Seen int64
}
type ticket struct{Client string; Until time.Time}
var consoleLock sync.Mutex
var reports=map[string]liveReport{}
var tickets=map[string]ticket{}
func newID()string{var b [24]byte;rand.Read(b[:]);return hex.EncodeToString(b[:])}
func consoleError(c *gin.Context,msg string){c.AbortWithStatusJSON(400,gin.H{"error":msg})}
func requireUI(c *gin.Context){
 if c.GetHeader("X-Komari-UI")!="1" || c.GetHeader("Sec-Fetch-Site")=="cross-site" || c.ContentType()!="application/json"{c.AbortWithStatus(403);return}
 c.Next()
}
func readPrefs(tx *gorm.DB,id string)(preferences,error){
 var row nodePolicy; var p preferences
 err:=tx.Where("id = ?",id).Limit(1).Find(&row).Error
 if err==nil && row.Payload!=""{err=json.Unmarshal([]byte(row.Payload),&p)}
 return p,err
}
func mountConsole(r *gin.Engine){
 db:=dbcore.GetDBInstance()
 if err:=db.AutoMigrate(&nodePolicy{});err!=nil{panic(err)}
 r.POST("/api/clients/joan",api.RequireRole(api.RoleClient),func(c *gin.Context){
   var in liveReport
   id:=c.GetString("client_uuid")
   if id=="" || c.ShouldBindJSON(&in)!=nil || len(in.Include)+len(in.Exclude)+len(in.Mounts)+len(in.Problem)+len(in.Build)+len(in.Revision)>4096 {consoleError(c,"上报格式不正确");return}
   in.Seen=time.Now().Unix()
   consoleLock.Lock();reports[id]=in;consoleLock.Unlock()
   p,e:=readPrefs(db,id);if e!=nil{c.AbortWithStatus(503);return}
   c.JSON(200,p)
 })
 r.POST("/api/clients/redeem",func(c *gin.Context){
   code:=c.GetHeader("X-Install-Ticket")
   consoleLock.Lock();v,ok:=tickets[code];delete(tickets,code);consoleLock.Unlock()
   if !ok||time.Now().After(v.Until){c.AbortWithStatus(403);return}
   token,e:=clients.GetClientTokenByUUID(v.Client);if e!=nil{c.AbortWithStatus(404);return}
   c.JSON(200,gin.H{"token":token})
 })
 r.POST("/api/admin/joan",api.RequireRole(api.RoleAdmin),requireUI,func(c *gin.Context){
   var in struct{ Action string; IDs []string; Day *int; Interval *float64; Include,Exclude,Mounts,Group *string; Up,Down uint64; Days int; Confirm string }
   if c.ShouldBindJSON(&in)!=nil||len(in.IDs)>500 {consoleError(c,"请求格式错误，单次最多 500 个节点");return}
   switch in.Action {
   case "list":
    nodes,e:=clients.GetAllClientBasicInfo();if e!=nil{c.AbortWithStatus(500);return}
    var size int64
    if fi,e:=os.Stat(flags.DatabaseFile);e==nil{size=fi.Size()}
    rows:=[]gin.H{}
    var entries []nodePolicy
    if db.Find(&entries).Error!=nil{c.AbortWithStatus(500);return}
    versions:=map[string]string{}
    for _,row:=range entries{var p preferences;if json.Unmarshal([]byte(row.Payload),&p)==nil{versions[row.ID]=p.Revision}}
    consoleLock.Lock()
    for _,n:=range nodes{rows=append(rows,gin.H{"id":n.UUID,"name":n.Name,"group":n.Group,"version":n.Version,"actual":reports[n.UUID],"desired":versions[n.UUID]})}
    consoleLock.Unlock();c.JSON(200,gin.H{"rows":rows,"size":size,"now":time.Now().Unix()});return
   case "geo":
    if err:=geoip.UpdateDatabase();err!=nil{consoleError(c,"本地库未启用或下载校验失败，保留旧库");return}
    c.JSON(200,gin.H{"ok":true});return
   case "check":
    if flags.DatabaseType!="sqlite"{consoleError(c,"仅支持 SQLite");return}
    var status string
    if db.Raw("PRAGMA quick_check").Scan(&status).Error!=nil || status!="ok"{consoleError(c,"数据库检查未通过，请备份并排查");return}
    c.JSON(200,gin.H{"ok":true});return
   case "clean":
    if in.Days<7||in.Days>3650||in.Confirm!="PURGE"{consoleError(c,"请确认保留天数");return}
    if records.DeleteRecordBefore(time.Now().UTC().AddDate(0,0,-in.Days))!=nil{consoleError(c,"清理失败，请检查数据库");return}
    auditlog.Log(c.ClientIP(),c.GetString("uuid"),fmt.Sprintf("metrics retention %d days",in.Days),"maintenance")
    c.JSON(200,gin.H{"ok":true});return
   case "ticket":
    if len(in.IDs)!=1{consoleError(c,"请选择一个节点");return}
    if _,e:=clients.GetClientByUUID(in.IDs[0]);e!=nil{c.AbortWithStatus(404);return}
    code:=newID()
    consoleLock.Lock();defer consoleLock.Unlock()
    for k,v:=range tickets{if time.Now().After(v.Until)||v.Client==in.IDs[0]{delete(tickets,k)}}
    tickets[code]=ticket{in.IDs[0],time.Now().Add(5*time.Minute)}
    c.JSON(200,gin.H{"code":code});return
   case "configure","local","adjust":
   default:consoleError(c,"不支持的操作");return
   }
   if len(in.IDs)==0 || (in.Day!=nil && (*in.Day<0||*in.Day>31)) || (in.Interval!=nil && (*in.Interval<1||*in.Interval>300)) || in.Up>1<<60 || in.Down>1<<60 {consoleError(c,"请检查选择和数值范围");return}
   for _,x:=range []*string{in.Include,in.Exclude,in.Mounts,in.Group}{if x!=nil && (len(*x)>512||strings.ContainsAny(*x,"\x00\r\n")){consoleError(c,"字段过长或含无效字符");return}}
   if in.Group!=nil && len(*in.Group)>100 {consoleError(c,"分组名过长");return}
   if in.Action=="adjust" && in.Confirm!="APPLY"{consoleError(c,"请确认流量调整");return}
   if in.Mounts!=nil{for _,path:=range strings.Split(*in.Mounts,";"){if strings.HasPrefix(path,"//")||strings.Contains(path,"..")||strings.Contains(path,"\\"){consoleError(c,"挂载点请使用本地绝对路径，Windows 使用正斜线");return}}}
   revision:=newID()
   consoleLock.Lock()
   err:=db.Transaction(func(tx *gorm.DB)error{
    for _,id:=range in.IDs{
     var n models.Client
     if tx.Select("uuid").Where("uuid = ?",id).First(&n).Error!=nil{return fmt.Errorf("找不到所选节点")}
     p,e:=readPrefs(tx,id);if e!=nil{return fmt.Errorf("无法加载节点配置")}
     switch in.Action {
     case "configure":
      if in.Group!=nil{if e=tx.Model(&models.Client{}).Where("uuid = ?",id).Update("group",*in.Group).Error;e!=nil{return fmt.Errorf("分组保存失败")}}
      if in.Day!=nil{p.Day=in.Day}
      if in.Interval!=nil{p.Interval=in.Interval}
      if in.Include!=nil{p.Include=in.Include}
      if in.Exclude!=nil{p.Exclude=in.Exclude}
      if in.Mounts!=nil{p.Mounts=in.Mounts}
     case "local":p=preferences{}
     case "adjust":
      v:=reports[id]
      if time.Now().Unix()-v.Seen>90||v.Period<=0||p.Revision!=v.Revision{return fmt.Errorf("请等所有选中节点在线、已开启月统计且已同步后再调整")}
      p.Adjust=&adjustment{revision,v.Period,in.Up,in.Down}
     }
     p.Revision=revision;payload,_:=json.Marshal(p)
     if tx.Save(&nodePolicy{ID:id,Payload:string(payload)}).Error!=nil{return fmt.Errorf("保存失败")}
    }
    return nil
   })
   consoleLock.Unlock()
   if err!=nil{consoleError(c,err.Error());return}
   auditlog.Log(c.ClientIP(),c.GetString("uuid"),fmt.Sprintf("%s %d nodes",in.Action,len(in.IDs)),"node-settings")
   c.JSON(200,gin.H{"ok":true})
 })
}
type loginCount struct{Attempts int;Until time.Time}
var loginLock sync.Mutex
var attempts=map[string]loginCount{}
func loginGate(c *gin.Context){
 ip:=c.ClientIP();now:=time.Now()
 loginLock.Lock()
 if len(attempts)>2048{for key,a:=range attempts{if now.After(a.Until){delete(attempts,key)}}}
 v:=attempts[ip];if now.After(v.Until){v=loginCount{0,now.Add(5*time.Minute)}}
 if v.Attempts>=10||len(attempts)>8192{loginLock.Unlock();c.AbortWithStatusJSON(http.StatusTooManyRequests,gin.H{"error":"尝试过多，请稍后重试"});return}
 v.Attempts++;attempts[ip]=v;loginLock.Unlock()
 c.Next()
 if c.Writer.Status()==200{loginLock.Lock();delete(attempts,ip);loginLock.Unlock()}else if c.Writer.Status()==401{auditlog.Log(ip,"","password or verification failed","login")}
}
