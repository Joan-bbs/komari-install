import (
    "context"
    "crypto/tls"
    "io"
    "log"
    "net"
    "net/http"
    "strings"
    "time"
    "github.com/komari-monitor/komari-agent/dnsresolver"
)

// Ask only the configured panel over the selected address family.
// No token, cookies, redirects, or third-party fallback.
func panelAddress(family string) string {
    base:=strings.TrimRight(flags.Endpoint,"/")
    if base=="" {return ""}
    d:=dnsresolver.GetNetDialer(3*time.Second)
    tr:=&http.Transport{TLSClientConfig:&tls.Config{InsecureSkipVerify:flags.IgnoreUnsafeCert},DisableKeepAlives:true, DialContext:func(ctx context.Context, _, addr string)(net.Conn,error){
        return d.DialContext(ctx, family,addr)
    }}
    client:=&http.Client{Timeout:4*time.Second, Transport:tr,
        CheckRedirect:func(*http.Request,[]*http.Request)error{return http.ErrUseLastResponse}}
    req,err:=http.NewRequest("GET",base+"/api/clients/ip",nil)
    if err!=nil{return ""}
    if flags.CFAccessClientID!="" {req.Header.Set("CF-Access-Client-Id",flags.CFAccessClientID)}
    if flags.CFAccessClientSecret!="" {req.Header.Set("CF-Access-Client-Secret",flags.CFAccessClientSecret)}
    res,err:=client.Do(req)
    if err!=nil{return ""}
    defer res.Body.Close()
    if res.StatusCode!=http.StatusOK{return ""}
    body,err:=io.ReadAll(io.LimitReader(res.Body,128))
    if err!=nil{return ""}
    ip:=net.ParseIP(strings.TrimSpace(string(body)))
    if ip==nil || !ip.IsGlobalUnicast() || ip.IsPrivate() || (ip.To4()!=nil)!=(family=="tcp4") {return ""}
    return ip.String()
}
func localPublic(family string)string{
    addresses,_:=net.InterfaceAddrs()
    for _,a:=range addresses {
        if n,ok:=a.(*net.IPNet);ok {
            ip:=n.IP
            if ip.IsGlobalUnicast() && !ip.IsPrivate() && (ip.To4()!=nil)==(family=="tcp4"){return ip.String()}
        }
    }
    return ""
}
func address(family string)string{
    if ip:=panelAddress(family); ip!="" {return ip}
    return localPublic(family)
}
func GetIPv4Address()(string,error){return address("tcp4"),nil}
func GetIPv6Address()(string,error){return address("tcp6"),nil}

