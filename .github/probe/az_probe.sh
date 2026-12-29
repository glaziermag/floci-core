#!/bin/bash
# usage: az_probe.sh IMAGE MODE -> the steps of the report against a published floci-az image, twice
set -u
IMAGE=$1; MODE=$2; H='x-ms-version: 2023-11-03'; URL=http://localhost:4577/devstoreaccount1/demo
docker pull -q "$IMAGE" >/dev/null
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
for round in 1 2; do
  docker rm -f az >/dev/null 2>&1
  docker run --rm -d --name az -p 4577:4577 -e FLOCI_AZ_STORAGE_MODE="$MODE" "$IMAGE" >/dev/null
  timeout 60 bash -c 'until curl -sfo /dev/null http://localhost:4577/ready; do sleep 0.5; done' || echo "not ready"
  a=$(code -X PUT -H "$H" -d '' "$URL?restype=container")
  b=$(code -X PUT -H "$H" -d 'hello' "$URL/a.txt?comp=block&blockid=MDAwMQ==")
  c=$(code -X PUT -H "$H" -d '<BlockList><Latest>MDAwMQ==</Latest></BlockList>' "$URL/a.txt?comp=blocklist")
  g=$(curl -s -w ' [%{http_code}]' "$URL/a.txt" | tr -d '\n' | tail -c 60)
  echo "RESULT $IMAGE $MODE round $round: container $a, Put Block $b, Put Block List $c, GET a.txt: $g"
  docker logs az 2>&1 | grep -m1 -oE "UnsupportedFeatureError: Record components not available for record class [^ ]+"
done
docker rm -f az >/dev/null 2>&1; true
