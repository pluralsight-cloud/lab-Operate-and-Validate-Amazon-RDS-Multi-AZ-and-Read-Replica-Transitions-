# rds_traffic.sh

A bash script for generating continuous read and write traffic against a PostgreSQL RDS instance. Useful for observing real-time connection behavior during database events such as failovers, instance changes, and replication.

## Requirements

- `psql` (PostgreSQL client)
- `getent` (included in standard Linux distributions)
- `timeout` (included in standard Linux distributions)

## Usage
```bash
# Single endpoint
rds_traffic.sh <primary-endpoint>

# With read replica
rds_traffic.sh <primary-endpoint> <replica-endpoint>
```

## Configuration

The following variables are set at the top of the script and can be modified if needed:

| Variable | Default | Description |
|---|---|---|
| `DBNAME` | `labdb` | Target database name |
| `DBUSER` | `labuser` | Database user |
| `PGPASSWORD` | `Password1` | Database password |
| `PGCONNECT_TIMEOUT` | `10` | Seconds before a connection attempt times out |
| `PORT` | `5432` | PostgreSQL port |

## Behavior

### Traffic pattern
- **WRITE** requests are always sent to the primary endpoint
- **READ** requests are sent to the primary endpoint when running in single-endpoint mode
- **READ** requests alternate between the primary and replica endpoints when both are provided

### Output format
Each request prints a single line in the following format:
```
[TIMESTAMP]  TYPE   | ENDPOINT [RESOLVED_IP] | RESULT | LATENCYms
```

Example:
```
[2026-02-16 14:01:00]  WRITE  | my-instance.xyz.us-east-1.rds.amazonaws.com [10.0.1.45] | SUCCESS | 4ms
[2026-02-16 14:01:01]  READ   | my-instance.xyz.us-east-1.rds.amazonaws.com [10.0.1.45] | SUCCESS (rows: 12) | 3ms
[2026-02-16 14:01:03]  WRITE  | my-instance.xyz.us-east-1.rds.amazonaws.com [10.0.1.45] | FAILED: could not connect to server | 15001ms
```

### Fields
- **TIMESTAMP** — time the request was initiated
- **TYPE** — `WRITE` (INSERT) or `READ` (SELECT COUNT)
- **ENDPOINT** — the hostname passed to the script
- **RESOLVED_IP** — the IP address the endpoint resolved to at the time of the request; displays `unresolved` if DNS lookup fails
- **RESULT** — `SUCCESS` with row count for reads, or `FAILED` with the error message
- **LATENCY** — total time for the request in milliseconds, including connection time; capped at ~15,000ms by the `timeout` wrapper

### Timing
- One write and one read are issued per loop cycle
- A 1-second sleep follows each request
- Under normal conditions, one new line appears approximately every second

### Initialization
On startup the script creates a `lab_traffic` table in the target database if one does not already exist. This operation is idempotent and safe to run multiple times.

## Stopping the script

Press **Ctrl+C** at any time to stop the script.
