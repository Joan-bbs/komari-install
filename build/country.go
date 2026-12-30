package geoip
import (
 _ "embed"
 "net"
 "fmt"
 "encoding/json"
 "crypto/sha256"
 "os"
 "net/http"
 "time"
 "io"
 "compress/gzip"
 "bytes"
 "github.com/oschwald/maxminddb-golang"
)
//go:embed dbip-country.mmdb
var database []byte
const overridePath="./data/joan-country.mmdb"
type MaxMindGeoIPService struct {db *maxminddb.Reader}
func NewMaxMindGeoIPService()(*MaxMindGeoIPService,error){
 if b,e:=os.ReadFile(overridePath);e==nil{if db,e:=maxminddb.FromBytes(b);e==nil{return &MaxMindGeoIPService{db},nil}}
 db,e:=maxminddb.FromBytes(database);if e!=nil{return nil,e};return &MaxMindGeoIPService{db},nil
}
func(s *MaxMindGeoIPService) Name()string{return "DB-IP Lite (local)"}
func(s *MaxMindGeoIPService) Close()error{return s.db.Close()}
func(s *MaxMindGeoIPService) UpdateDatabase()error{
 client:=http.Client{Timeout:60*time.Second,Transport:&http.Transport{},CheckRedirect:func(r *http.Request,chain []*http.Request)error{if r.URL.Scheme!="https"||len(chain)>5{return fmt.Errorf("invalid redirect")};return nil}}
 fetch:=func(url string,limit int64)([]byte,error){
  r,e:=client.Get(url);if e!=nil{return nil,e};defer r.Body.Close()
  if r.StatusCode!=200{return nil,fmt.Errorf("HTTP %d",r.StatusCode)}
  return io.ReadAll(io.LimitReader(r.Body,limit))
 }
 meta,e:=fetch("https://api.github.com/repos/Joan-bbs/komari-install/releases/latest",2<<20);if e!=nil{return e}
 var r struct{Assets []struct{Name,Digest string;ID int64}}
 if e=json.Unmarshal(meta,&r);e!=nil{return e}
 for _,a:=range r.Assets{
  if a.Name!="dbip-country-lite.mmdb.gz"{continue}
  b,e:=fetch("https://github.com/Joan-bbs/komari-install/releases/latest/download/dbip-country-lite.mmdb.gz",32<<20)
  if e!=nil||fmt.Sprintf("sha256:%x",sha256.Sum256(b))!=a.Digest{return fmt.Errorf("checksum failed")}
  gz,e:=gzip.NewReader(bytes.NewReader(b));if e!=nil{return e};defer gz.Close()
  data,e:=io.ReadAll(io.LimitReader(gz,64<<20));if e!=nil{return e}
  db,e:=maxminddb.FromBytes(data);if e!=nil{return e}
  probe:=&MaxMindGeoIPService{db}
  if v,e:=probe.GetGeoInfo(net.ParseIP("8.8.8.8"));e!=nil||len(v.ISOCode)!=2{db.Close();return fmt.Errorf("invalid country data")}
  tmp,e:=os.CreateTemp("./data",".mmdb-*");if e!=nil{return e};defer os.Remove(tmp.Name())
  _,e=tmp.Write(data);ce:=tmp.Close();if e!=nil{return e};if ce!=nil{return ce}
  if e=os.Rename(tmp.Name(),overridePath);e!=nil{return e}
  old:=s.db;s.db=db;old.Close();return nil
 }
 return fmt.Errorf("missing country asset")
}
func (s *MaxMindGeoIPService) GetGeoInfo(ip net.IP)(*GeoInfo,error) {
    var r struct {
        Country struct {
            ISOCode string `maxminddb:"iso_code"`
            Names map[string]string `maxminddb:"names"`
        } `maxminddb:"country"`
    }
    if err:=s.db.Lookup(ip,&r);err!=nil {return nil,err}
    name:=r.Country.Names["en"]
    if name=="" {name=r.Country.ISOCode}
    return &GeoInfo{ISOCode:r.Country.ISOCode,Name:name},nil
}
