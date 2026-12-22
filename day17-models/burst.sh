#!/usr/bin/env bash
# Usage: bash burst.sh <deployment-name> <number-of-requests>
# Fires all requests at the same time and counts HTTP status codes.
MODEL="$1"; N="${2:-20}"
ENDPOINT=$(terraform output -raw endpoint)
TOKEN=$(az account get-access-token --resource https://cognitiveservices.azure.com --query accessToken -o tsv)
BODY="{\"model\":\"$MODEL\",\"max_tokens\":300,\"messages\":[{\"role\":\"user\",\"content\":\"Say hi.\"}]}"
rm -rf codes && mkdir codes

for i in $(seq 1 "$N"); do
  curl -s -o /dev/null -w '%{http_code}\n' "$ENDPOINT/openai/v1/chat/completions" \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
    -d "$BODY" > "codes/$i.txt" &     # each request writes its own file
done
wait

echo "Status codes for $N requests to $MODEL:"
cat codes/*.txt | sort | uniq -c