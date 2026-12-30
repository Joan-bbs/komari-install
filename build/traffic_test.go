package netstatic
import ("testing";"time";"os";"sync")
func TestMidnight(t *testing.T){
 SaveFilePath=t.TempDir()+"/traffic.json"
 d:=time.Now();midnight:=uint64(time.Date(d.Year(),d.Month(),1,0,0,0,0,time.Local).Unix())
 ensureInitLocked()
 staticCache["eth0"]=[]TrafficData{{midnight-1,10,20},{midnight,1,2},{midnight+1,3,4}}
 flushCacheLocked(midnight+20)
 got,_:=GetTotalTrafficBetween(midnight,0)
 if got["eth0"].Tx!=4||got["eth0"].Rx!=6{t.Fatal(got)}
 if configOrDefault(NetStaticConfig{SaveInterval:600}).SaveInterval!=60{t.Fatal("old timer")}
 for i:=0;i<2;i++{if err:=saveToFileLocked();err!=nil{t.Fatal(err)}}
 if err:=os.WriteFile(SaveFilePath,[]byte("bad"),0600);err!=nil{t.Fatal(err)}
 if err:=loadFromFileLocked();err!=nil{t.Fatal(err)}
 if len(store.Interfaces["eth0"])==0 {t.Fatal("recovery")}
 var wg sync.WaitGroup
 for i:=0;i<5;i++{wg.Add(1);go func(){defer wg.Done();StartOrContinue();SetNewConfig(NetStaticConfig{});GetTotalTrafficBetween(0,0);Stop()}()}
 wg.Wait()
}
