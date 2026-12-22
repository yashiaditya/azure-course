#!/usr/bin/env bash
# Usage: bash eval.sh <deployment-name>
# Scores one model on golden.txt: accuracy, latency, tokens.
MODEL="$1"
ENDPOINT=$(terraform output -raw endpoint)
TOKEN=$(az account get-access-token --resource https://cognitiveservices.azure.com --query accessToken -o tsv)
correct=0; total=0; tokens=0; time_sum=0

while IFS='|' read -r question expected || [ -n "$question" ]; do
  expected=${expected%$'\r'}               # remove Windows line endings
  [ -z "$question" ] && continue
  body=$(printf '{"model":"%s","max_tokens":1000,"messages":[{"role":"user","content":"%s Answer with one word or number only."}]}' "$MODEL" "$question")
  out=$(curl -s -w '\n%{time_total}' "$ENDPOINT/openai/v1/chat/completions" \
        -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "$body")
  secs=$(echo "$out" | tail -1)
  json=$(echo "$out" | sed '$d')
  answer=$(echo "$json" | grep -o '"content":"[^"]*"' | head -1 | cut -d'"' -f4)
  used=$(echo "$json" | grep -o '"total_tokens":[0-9]*' | cut -d: -f2)
  total=$((total+1)); tokens=$((tokens+${used:-0}))
  time_sum=$(awk -v a="$time_sum" -v b="$secs" 'BEGIN{print a+b}')
  if echo "$json" | grep -q '"error"'; then mark=ERR
  elif echo "$answer" | grep -qi "$expected"; then mark=PASS; correct=$((correct+1))
  else mark=FAIL; fi
  printf '%-4s %-52s want=%-9s got=%-12s %5ss %5s tok\n' "$mark" "$question" "$expected" "$answer" "$secs" "${used:-0}"
  sleep 15                                  # stay under 5K tokens-per-minute
done < golden.txt

echo "------"
avg=$(awk -v t="$time_sum" -v n="$total" 'BEGIN{printf "%.2f", t/n}')
echo "$MODEL: $correct/$total correct | avg ${avg}s | avg $((tokens/total)) tokens"