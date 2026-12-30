package update
import ("testing";"strconv")
func TestReleaseSeries(t *testing.T){
 for _,s:=range []string{series+"3",series+strconv.Itoa(revision),series+"50-test","1.2.14","komari-1.2.5-agent-1.2.14-r50"} {
 if (release{Tag:s}).newer(){t.Fatal(s)}
 }
 next:=series+strconv.Itoa(revision+1)
 if !(release{Tag:next}).newer()||(release{Tag:next,Preview:true}).newer(){t.Fatal("channel")}
}
