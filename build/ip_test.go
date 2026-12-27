package monitoring
import ("testing";"net/http";"net/http/httptest";"fmt")
func TestPanelAddress(t *testing.T){
    old:=flags.Endpoint
    defer func(){flags.Endpoint=old}()
    panel:=httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
        if r.URL.RequestURI()!="/api/clients/ip" || r.Header.Get("Authorization")!="" {t.Error("unexpected request")}
        fmt.Fprint(w,"8.8.8.8")
    }))
    defer panel.Close()
    flags.Endpoint=panel.URL
    if panelAddress("tcp4")!="8.8.8.8" {t.Fatal("no panel IP")}
}
