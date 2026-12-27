package geoip
import ("testing";"net")
func TestEmbeddedCountry(t *testing.T) {
    db,err:=NewMaxMindGeoIPService()
    if err!=nil {t.Fatal(err)}
    defer db.Close()
    for _,ip:=range []string{"8.8.8.8","2606:4700:4700::1111"} {
        v,err:=db.GetGeoInfo(net.ParseIP(ip))
        if err!=nil || len(v.ISOCode)!=2 {t.Fatalf("%s: %v %v",ip,v,err)}
    }
}
