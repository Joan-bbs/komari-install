#!/usr/bin/env bash
# Sourced only inside the disposable deployment test. Never print tokens.
admin(){
  curl -fsS -b "$stage/cookie" -H 'Content-Type: application/json' -H 'X-Komari-UI: 1' -d "$1" "$addr/api/admin/joan"
}
test "$(curl -sS -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -d '{}' "$addr/api/admin/joan")" = 401
nodeID=$(admin '{"Action":"list"}' |jq -er '.rows[]|select(.name=="Retained")|.id')
ticket=$(admin "{\"Action\":\"ticket\",\"IDs\":[\"$nodeID\"]}" | jq -er .code)
redeemed=$(curl -fsS -X POST -H "X-Install-Ticket: $ticket" "$addr/api/clients/redeem" |jq -er .token)
test "$token" = "$redeemed"
test "$(curl -sS -X POST -H "X-Install-Ticket: $ticket" -o /dev/null -w '%{http_code}' "$addr/api/clients/redeem")" = 403
admin "{\"Action\":\"configure\",\"IDs\":[\"$nodeID\"],\"Day\":1,\"Interval\":3,\"Group\":\"test\"}" |jq -e .ok
wait_report(){
  for attempt in {1..38};do
    if admin '{"Action":"list"}' |jq -e ".rows[]|select(.id==\"$nodeID\" and .desired==.actual.Revision and .actual.Interval==3 and .actual.Period>0 and ($1))" >/dev/null;then return 0;fi
    sleep 2
  done
  echo "Agent did not acknowledge $1"; return 1
}
wait_report true
admin "{\"Action\":\"adjust\",\"IDs\":[\"$nodeID\"],\"Up\":123456789,\"Down\":987654321,\"Confirm\":\"APPLY\"}" |jq -e .ok
wait_report '.actual.Up>=123456789 and .actual.Down>=987654321'
admin "{\"Action\":\"adjust\",\"IDs\":[\"$nodeID\"],\"Up\":0,\"Down\":0,\"Confirm\":\"APPLY\"}" |jq -e .ok
wait_report '.actual.Up<123456789 and .actual.Down<987654321'
echo 'One-use credentials, live interval, group update and traffic adjustments verified.'
