#!/usr/bin/env bash
# Usage: bash measure.sh <run-id>   -> seconds per job + total
RUN="$1"
gh run view "$RUN" --json jobs --jq '.jobs[] | [.name, .startedAt, .completedAt] | @tsv' |
while IFS=$'\t' read -r name start end; do
  echo "$(( $(date -d "$end" +%s) - $(date -d "$start" +%s) ))s  $name"
done
gh run view "$RUN" --json createdAt,updatedAt --jq '[.createdAt, .updatedAt] | @tsv' |
{ IFS=$'\t' read -r start end; echo "TOTAL: $(( $(date -d "$end" +%s) - $(date -d "$start" +%s) ))s"; }