#!/bin/bash
# usage: native_probe.sh floci-az|floci-gcp BINARY -> combined batch in wal mode, kill -9, restart on the same log, read back
set -u
KIND=$1; BIN=$(realpath "$2"); W=$(mktemp -d); cd "$W" || exit 1
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
start() {
  if [ "$KIND" = floci-az ]; then
    FLOCI_AZ_STORAGE_MODE=wal FLOCI_AZ_STORAGE_PERSISTENT_PATH="$W/data" "$BIN" -Dquarkus.http.host=0.0.0.0 > "$W/log$1" 2>&1 &
    PID=$!; timeout 60 bash -c 'until curl -sfo /dev/null http://localhost:4577/ready; do sleep 0.5; done'
  else
    FLOCI_GCP_STORAGE_MODE=wal FLOCI_GCP_STORAGE_PERSISTENT_PATH="$W/data" "$BIN" -Dquarkus.http.host=0.0.0.0 > "$W/log$1" 2>&1 &
    PID=$!; timeout 60 bash -c 'until curl -so /dev/null http://localhost:4588/; do sleep 0.5; done'
  fi
}
mkdir -p data; start 1
if [ "$KIND" = floci-az ]; then
  H='x-ms-version: 2023-11-03'; URL=http://localhost:4577/devstoreaccount1/demo
  a=$(code -X PUT -H "$H" -d '' "$URL?restype=container"); b=$(code -X PUT -H "$H" -d 'hello' "$URL/a.txt?comp=block&blockid=MDAwMQ==")
  c=$(code -X PUT -H "$H" -d '<BlockList><Latest>MDAwMQ==</Latest></BlockList>' "$URL/a.txt?comp=blocklist")
  read_back() { curl -s -w ' [%{http_code}]' "$URL/a.txt"; }
  echo "RESULT floci-az: container $a, Put Block $b, Put Block List $c, GET a.txt: $(read_back)"
else
  Z=http://localhost:4588/dns/v1/projects/p1/managedZones
  post() { code -X POST -H 'content-type: application/json' -d "$2" "$1"; }
  R1='{"name":"www.example.com.","type":"A","ttl":300,"rrdatas":["192.0.2.1"]}'; R2=${R1/192.0.2.1/192.0.2.2}
  a=$(post "$Z" '{"name":"z","dnsName":"example.com.","description":""}'); b=$(post "$Z/z/changes" "{\"additions\":[$R1]}")
  c=$(post "$Z/z/changes" "{\"deletions\":[$R1],\"additions\":[$R2]}")
  read_back() { curl -s "$Z/z/rrsets?name=www.example.com.&type=A" | tr -d '\n ' | grep -oE '"rrdatas":\[[^]]*\]'; }
  echo "RESULT floci-gcp: zone $a, add $b, replace $c, record now: $(read_back)"
fi
kill -9 "$PID"; wait "$PID" 2>/dev/null
# a mixed batch record is op 0x05, a length, then the CBOR map {"deletes": [...], "puts": {...}}
echo "RESULT $KIND logs holding a mixed batch at kill -9: $(LC_ALL=C grep -rla 'gdeletes' data | tr '\n' ' ')"
find data -type f -size +0 | head -20
start 2
echo "RESULT $KIND after kill -9 and restart: $(read_back)"
grep -hE "ERROR|UnsupportedFeatureError" log1 log2 | head -5
kill "$PID"; true
