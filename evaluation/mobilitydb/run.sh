#!/usr/bin/env bash
# MobilityDB against PostGIS: the six trajectory queries of T087 (T096 reuses this). See README.md.
#
#   evaluation/mobilitydb/run.sh <scratch-db> <project-uuid> <out-dir>
#
# For every file in queries/ (NN-name.mdb.sql and NN-name.pg.sql): 1 warm-up run and 10 timed runs of
# EXPLAIN (ANALYZE, TIMING OFF, SUMMARY ON), the median, minimum and maximum of "Execution Time"; and the SQL length of the
# file (lines that are neither blank nor comments, and characters after collapsing whitespace). No index configurations:
# the databases are used as they are. Needs t087_visit_trip, built by build.sql, in the scratch database.
# Never runs on the dev database `butterfly`. Output: <out-dir>/results.csv and <out-dir>/raw/.
set -euo pipefail

[ $# -eq 3 ] || { echo "Usage: run.sh <scratch-db> <project-uuid> <out-dir>" >&2; exit 1; }
db=$1; project=$2; out=$3
case "$db" in butterfly|postgres|template0|template1)
  echo "Refusing to benchmark database '$db'. Use a scratch database (README.md)." >&2; exit 1;; esac
[[ $project =~ ^[0-9a-f-]{36}$ ]] || { echo "Not a uuid: $project" >&2; exit 1; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/../.." && pwd)
cd "$root"
RUNS=10

psql_db() {
  docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml \
    exec -T db psql -U django_app -d "$db" -X -q -v ON_ERROR_STOP=1 -v "project=$project" "$@"
}

# Safety: psql must be on the database we named, it must hold the project and the trips.
[ "$(psql_db -Atc 'select current_database()' </dev/null)" = "$db" ] || { echo "Wrong database" >&2; exit 1; }
[ "$(psql_db -Atc "select count(*) from project where id = '$project'" </dev/null)" = 1 ] || {
  echo "Project $project is not in $db" >&2; exit 1; }
psql_db -Atc 'select count(*) from t087_visit_trip' </dev/null >/dev/null 2>&1 || {
  echo "t087_visit_trip is missing in $db: run build.sql first (README.md)" >&2; exit 1; }

mkdir -p "$out/raw"
csv="$out/results.csv"
echo "query,side,lines,chars,median_ms,min_ms,max_ms" > "$csv"

# SQL length: drop comment and blank lines, then count lines and characters with whitespace collapsed.
sql_length() { # <file>
  local body lines chars
  body=$(grep -v -E '^[[:space:]]*(--.*)?$' "$1")
  lines=$(printf '%s\n' "$body" | grep -c .)
  chars=$(printf '%s' "$body" | tr -s '[:space:]' ' ' | sed -e 's/^ //' -e 's/ $//' | tr -d '\n' | wc -c)
  echo "$lines,$chars"
}

for qfile in "$here"/queries/[0-9]*.sql; do
  base=$(basename "$qfile" .sql)            # 01-length.mdb
  name=${base%.*}; side=${base##*.}         # 01-length, mdb
  case "$side" in mdb|pg) ;; *) echo "Skipping $qfile (not NN-name.mdb.sql or .pg.sql)" >&2; continue;; esac
  tables=$(sed -n 's/^-- tables: *//p' "$qfile")
  [ -n "$tables" ] || { echo "No '-- tables:' header in $qfile" >&2; exit 1; }
  script="$out/raw/$base.run.sql"; log="$out/raw/$base.out"
  {
    for ((i = 0; i <= RUNS; i++)); do
      echo "EXPLAIN (ANALYZE, TIMING OFF, SUMMARY ON)"; cat "$qfile"; echo
    done
  } > "$script"
  if ! psql_db < "$script" > "$log" 2> "$log.err"; then
    echo "  $base FAILED: $(head -c 300 "$log.err")" >&2
    echo "$name,$side,FAILED,,,," >> "$csv"; continue
  fi
  # the first Execution Time is the warm-up
  times=$(awk '/Execution Time:/{print $3}' "$log" | tail -n "$RUNS" | sort -n)
  if [ "$(echo "$times" | grep -c .)" -ne "$RUNS" ]; then
    echo "  $base FAILED: expected $RUNS timings, got $(echo "$times" | grep -c .)" >&2
    echo "$name,$side,FAILED,,,," >> "$csv"; continue
  fi
  median=$(echo "$times" | awk '{a[NR]=$1} END{print (NR%2)?a[(NR+1)/2]:(a[NR/2]+a[NR/2+1])/2}')
  min=$(echo "$times" | head -1); max=$(echo "$times" | tail -1)
  echo "$name,$side,$(sql_length "$qfile"),$median,$min,$max" >> "$csv"
  echo "  $base: median $median ms"
done
echo "Results: $csv"
