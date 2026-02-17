#!/bin/bash

# -------------------------------------------------------
# RDS Traffic Generator
#
# Usage:
#   Primary only : ./rds_traffic.sh <primary-endpoint>
#   With replica : ./rds_traffic.sh <primary-endpoint> <replica-endpoint>
#
# WRITE traffic always goes to the primary endpoint.
# READ traffic alternates between primary and replica when both are provided.
# Each request prints timestamp, type, endpoint hostname, resolved IP,
# result, and latency in ms. The IP will change after a Multi-AZ failover,
# confirming which physical instance is serving traffic.
# -------------------------------------------------------

PRIMARY="$1"
REPLICA="$2"
DBNAME="labdb"
DBUSER="labuser"
export PGPASSWORD="Password1"
export PGCONNECT_TIMEOUT=10
PORT=5432

if [ -z "$PRIMARY" ]; then
  echo "Usage: $0 <primary-endpoint> [replica-endpoint]"
  exit 1
fi

# Resolve a hostname to its current IP address.
# Uses getent (no extra packages needed). Falls back to 'unresolved' on failure.
resolve_ip() {
  local host="$1"
  local ip
  ip=$(getent hosts "$host" 2>/dev/null | awk '{print $1}' | head -1)
  echo "${ip:-unresolved}"
}

echo "================================================"
echo " RDS Traffic Generator"
echo " Primary  : $PRIMARY"
[ -n "$REPLICA" ] && echo " Replica  : $REPLICA"
echo " DB       : $DBNAME  |  User: $DBUSER"
echo " Press Ctrl+C to stop."
echo "================================================"
echo ""

# Initialize the table on the primary (safe to run multiple times)
echo "Initializing database table..."
if psql -h "$PRIMARY" -U "$DBUSER" -d "$DBNAME" -p $PORT -c "CREATE TABLE IF NOT EXISTS lab_traffic (id SERIAL PRIMARY KEY, note TEXT, ts TIMESTAMP DEFAULT NOW());" > /dev/null 2>&1; then
  echo "Table ready. Starting traffic loop..."
  echo ""
else
  echo "ERROR: Could not initialize table."
  echo "Check: RDS endpoint, credentials, and security group rules."
  exit 1
fi

READ_TOGGLE=0

while true; do

  # --- WRITE to primary ---
  TS=$(date '+%Y-%m-%d %H:%M:%S')
  PRIMARY_IP=$(resolve_ip "$PRIMARY")
  START_NS=$(date +%s%N)
  OUT=$(timeout 15 psql -h "$PRIMARY" -U "$DBUSER" -d "$DBNAME" -p $PORT -c "INSERT INTO lab_traffic (note) VALUES ('write-$TS');" 2>&1)
  ELAPSED=$(( ($(date +%s%N) - START_NS) / 1000000 ))
  if echo "$OUT" | grep -q '^INSERT'; then
    echo "[$TS]  WRITE  | $PRIMARY [$PRIMARY_IP] | SUCCESS | ${ELAPSED}ms"
  else
    MSG=$(echo "$OUT" | tail -1)
    echo "[$TS]  WRITE  | $PRIMARY [$PRIMARY_IP] | FAILED: $MSG | ${ELAPSED}ms"
  fi

  sleep 1

  # --- READ (alternates between primary and replica if replica is provided) ---
  TS=$(date '+%Y-%m-%d %H:%M:%S')
  if [ -n "$REPLICA" ]; then
    if [ "$READ_TOGGLE" -eq 0 ]; then
      READ_HOST="$PRIMARY"
      READ_TOGGLE=1
    else
      READ_HOST="$REPLICA"
      READ_TOGGLE=0
    fi
  else
    READ_HOST="$PRIMARY"
  fi

  READ_IP=$(resolve_ip "$READ_HOST")
  START_NS=$(date +%s%N)
  OUT=$(timeout 15 psql -h "$READ_HOST" -U "$DBUSER" -d "$DBNAME" -p $PORT -c "SELECT COUNT(*) FROM lab_traffic;" 2>&1)
  ELAPSED=$(( ($(date +%s%N) - START_NS) / 1000000 ))
  if echo "$OUT" | grep -qE '^[[:space:]]+[0-9]+'; then
    COUNT=$(echo "$OUT" | grep -oE '[0-9]+' | head -1)
    echo "[$TS]  READ   | $READ_HOST [$READ_IP] | SUCCESS (rows: $COUNT) | ${ELAPSED}ms"
  else
    MSG=$(echo "$OUT" | tail -1)
    echo "[$TS]  READ   | $READ_HOST [$READ_IP] | FAILED: $MSG | ${ELAPSED}ms"
  fi

  sleep 1

done
