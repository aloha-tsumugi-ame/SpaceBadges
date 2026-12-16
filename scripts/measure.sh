#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh
pid="$(agent_pid)"
[[ "$pid" =~ ^[0-9]+$ ]] || { echo 'SpaceBadges 本体を1個だけ起動してください。' >&2; exit 1; }
export LC_ALL=C
# CPU time deltas (user + kernel), RSS in KiB. Keep only aggregate counts.
for i in {0..60}; do
  line="$(ps -p "$pid" -o time=,rss=)" || { echo '計測中にプロセスが終了しました。' >&2; exit 1; }
  printf '%s %s\n' "$(date +%s)" "$line"
  if [[ $i != 60 ]]; then sleep 1; fi
done | awk '
function seconds(t,a,n) {n=split(t,a,":"); return a[n]+60*a[n-1]+(n>2 ? a[n-2]*3600 : 0)}
NR==1 { start=$1; cpu=seconds($2); min=$3 }
{ rss+=$3; if ($3<min) min=$3; if ($3>max) max=$3 }
END {if (NR!=61 || $1-start<60) exit 1;
printf "elapsed_s=%d samples=%d cpu_s=%.2f one_core_pct=%.3f rss_MiB_mean=%.2f min=%.2f max=%.2f\n", $1-start, NR, seconds($2)-cpu, 100*(seconds($2)-cpu)/($1-start), rss/NR/1024, min/1024, max/1024 }'
