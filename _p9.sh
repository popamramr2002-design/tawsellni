#!/bin/bash
cd /workspace/q5
export GH_TOKEN=$(cat /home/sandbox/.vault/github-deploy-token-instinct-deploy-19328b/password)
for i in $(seq 1 7); do
  sleep 15
  out=$(gh run list --limit 20 --json name,status,conclusion,headSha 2>/dev/null | jq -r '.[] | select(.headSha[0:8]=="c4580277") | "\(.name) \(.status)/\(.conclusion // "-")"' | sort -u)
  echo "--- poll $i"
  echo "$out"
  if [ -n "$out" ] && ! echo "$out" | grep -qE "in_progress|queued|pending"; then echo DONE; break; fi
done
