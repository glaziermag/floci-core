#!/bin/bash
# usage: gcp_probe.sh IMAGE MODE -> replace a Cloud DNS record in one change (one deletion, one addition), twice
set -u
IMAGE=$1; MODE=$2; Z=http://localhost:4588/dns/v1/projects/p1/managedZones
docker pull -q "$IMAGE" >/dev/null
post() { curl -s -o /dev/null -w '%{http_code}' -X POST -H 'content-type: application/json' -d "$2" "$1"; }
R1='{"name":"www.example.com.","type":"A","ttl":300,"rrdatas":["192.0.2.1"]}'; R2=${R1/192.0.2.1/192.0.2.2}
for round in 1 2; do
  docker rm -f gcp >/dev/null 2>&1
  docker run --rm -d --name gcp -p 4588:4588 -e FLOCI_GCP_STORAGE_MODE="$MODE" "$IMAGE" >/dev/null
  timeout 60 bash -c 'until curl -so /dev/null http://localhost:4588/; do sleep 0.5; done' || echo "not ready"
  a=$(post "$Z" '{"name":"z","dnsName":"example.com.","description":""}')
  b=$(post "$Z/z/changes" "{\"additions\":[$R1]}")
  c=$(post "$Z/z/changes" "{\"deletions\":[$R1],\"additions\":[$R2]}")
  g=$(curl -s "$Z/z/rrsets?name=www.example.com.&type=A" | tr -d '\n ' | grep -oE '"rrdatas":\[[^]]*\]')
  echo "RESULT $IMAGE $MODE round $round: zone $a, add $b, replace $c, record now: $g"
  docker logs gcp 2>&1 | grep -m1 -oE "UnsupportedFeatureError: Record components not available for record class [^ ]+"
done
docker rm -f gcp >/dev/null 2>&1; true
