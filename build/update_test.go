package update
import "testing"
func TestReleaseSeries(t *testing.T){
 for _,s:=range []string{series+"3",series+"4",series+"5-test","1.2.14","komari-1.2.5-agent-1.2.14-r5"} {
 if (release{Tag:s}).newer(){t.Fatal(s)}
 }
 if !(release{Tag:series+"5"}).newer()||(release{Tag:series+"5",Preview:true}).newer(){t.Fatal("channel")}
}
