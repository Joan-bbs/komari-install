package monitoring
import "testing"
func TestTrafficOverride(t *testing.T){
 local=saved{Period:10,Applied:"1",BaseUp:100,BaseDown:200,StartUp:10,StartDown:0}
 up,down:=account(108,217,10);if up!=18||down!=17{t.Fatal(up,down)}
 up,down=account(1,2,11);if up!=1||down!=2{t.Fatal(up,down)}
 v:=-1;if validPlan(Policy{Day:&v}){t.Fatal("invalid day")}
}
