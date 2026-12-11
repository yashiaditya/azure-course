#!/usr/bin/env bash
# Measure pipeline speed so you can quote a real before/after number.
# Usage: ./scripts/pipeline-timing.sh [workflow-file] [runs]
# Example: run Apps CI/CD once with optimized=false (baseline) and a few times
# normally, then compare the averages this prints.
set -euo pipefail
WF="${1:-apps-ci-cd.yml}"
N="${2:-20}"

gh run list --workflow "$WF" -L "$N" --status success \
  --json databaseId,event,displayTitle,startedAt,updatedAt |
jq -r '
  map(. + {secs: ((.updatedAt | fromdateiso8601) - (.startedAt | fromdateiso8601))})
  | (["RUN", "EVENT", "MINUTES", "TITLE"] | @tsv),
    (.[] | [.databaseId, .event, ((.secs / 60 * 10 | round) / 10), .displayTitle[0:50]] | @tsv),
    "",
    "Average by trigger (workflow_dispatch = your baseline if you ran optimized=false):",
    (group_by(.event)[] | "  \(.[0].event): \(((map(.secs) | add / length) / 60 * 10 | round) / 10) min over \(length) runs")
' | column -t -s $'\t'
