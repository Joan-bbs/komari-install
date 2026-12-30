package update

import (
 "crypto"
 "crypto/sha256"
 "encoding/hex"
 "encoding/json"
 "fmt"
 "io"
 "log"
 "net/http"
 "os"
 "runtime"
 "strconv"
 "strings"
 "time"
 "github.com/blang/semver"
 apply "github.com/inconshreveable/go-update"
)

var CurrentVersion = "0.0.1"
const Repo = "Joan-bbs/komari-install"
const series = "komari-1.2.5-agent-1.2.13-r"
const revision = 6
type release struct {
 Tag string `json:"tag_name"`
 Draft bool `json:"draft"`
 Preview bool `json:"prerelease"`
 Assets []struct{Name string; Digest string} `json:"assets"`
}
func parseVersion(s string)(semver.Version,error){return semver.ParseTolerant(strings.TrimLeft(s,"vV"))}
func needUpdate(a,b semver.Version)bool{return b.Compare(a)>0}
func (r release) newer() bool {
 if r.Draft || r.Preview || !strings.HasPrefix(r.Tag,series){return false}
 n,e:=strconv.Atoi(strings.TrimPrefix(r.Tag,series))
 return e==nil && n>revision && r.Tag==series+strconv.Itoa(n)
}
// Independent transport: the panel's optional insecure certificate flag never affects downloads.
func get(url string)(io.ReadCloser,error){
 client:=http.Client{Transport:&http.Transport{},Timeout:120*time.Second,CheckRedirect:func(req *http.Request,via []*http.Request)error{
 if req.URL.Scheme!="https"||len(via)>5{return fmt.Errorf("unsafe redirect")};return nil}}
 res,err:=client.Get(url);if err!=nil{return nil,err}
 if res.StatusCode!=200 {res.Body.Close();return nil,fmt.Errorf("update: %s",res.Status)}
 return res.Body,nil
}
func CheckAndUpdate()error{
 data,err:=get("https://api.github.com/repos/"+Repo+"/releases/latest")
 if err!=nil{return err}
 var r release
 err=json.NewDecoder(io.LimitReader(data,2<<20)).Decode(&r);data.Close()
 if err!=nil{return err};if !r.newer(){return nil}
 name:="komari-agent-"+runtime.GOOS+"-"+runtime.GOARCH
 if runtime.GOOS=="windows"{name+=".exe"}
 for _,a:=range r.Assets{
 if a.Name!=name||!strings.HasPrefix(a.Digest,"sha256:"){continue}
 digest,err:=hex.DecodeString(a.Digest[7:]);if err!=nil||len(digest)!=sha256.Size{return fmt.Errorf("invalid digest")}
 body,err:=get("https://github.com/"+Repo+"/releases/download/"+r.Tag+"/"+name);if err!=nil{return err}
 err=apply.Apply(io.LimitReader(body,100<<20),apply.Options{Checksum:digest,Hash:crypto.SHA256})
 body.Close();if err!=nil{return err}
 log.Printf("Updated to %s; restarting",r.Tag)
 os.Exit(42)
 }
 return fmt.Errorf("no verified asset for %s",name)
}
func DoUpdateWorks(){
 ticker:=time.NewTicker(6*time.Hour);defer ticker.Stop()
 for range ticker.C{if err:=CheckAndUpdate();err!=nil{log.Print(err)}}
}
