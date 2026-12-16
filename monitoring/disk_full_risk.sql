/*
 * Script: disk_full_risk.sql
 * Purpose: One-page view of what can fill a Postgres volume: WAL, temp files, data
 *
 * Usage:
 *   psql -d database_name -f monitoring/disk_full_risk.sql
 *
 * Requirements:
 *   - PostgreSQL 15+
 *   - Privileges: pg_monitor role or superuser
 *
 * Output:
 *   - WAL on disk (segment count and total size) versus max_wal_size
 *   - Temp file activity per database since the last stats reset
 *   - Temp files currently on disk
 *   - Database sizes
 *   - Tablespace sizes
 *
 * Notes:
 *   - A Postgres volume fills from three directions: data you keep, WAL you
 *     cannot release, and work that spills to disk.
 *   - This script cannot see free space on the filesystem. Check it from the
 *     host or container, for example on Kubernetes:
 *       kubectl exec <pod> -c postgres -- df -h /var/lib/postgresql/data /var/lib/postgresql/wal
 *   - Alert on projected time until full, not on a fixed percentage.
 *   - Use monitoring/wal_archiver.sql and monitoring/wal_retention.sql to find
 *     the cause when WAL is large. Use disk-usage.sql for tables and indexes.
 *   - Temp file spikes come from large sorts and hashes. One bad query can
 *     write tens of gigabytes and release them again, so look for spikes.
 */
\ir ../lib/preflight.sql
DO $preflight$ BEGIN PERFORM pg_temp.pgtools_check('pg_monitor', NULL); END $preflight$;

-- WAL on disk
SELECT
    count(*) AS wal_segments,
    pg_size_pretty(sum(size)) AS wal_on_disk,
    pg_size_pretty((SELECT setting::bigint * 1024 * 1024
                    FROM pg_settings WHERE name = 'max_wal_size')) AS max_wal_size,
    CASE
        WHEN sum(size) > 4 * (SELECT setting::bigint * 1024 * 1024
                              FROM pg_settings WHERE name = 'max_wal_size')
            THEN 'CRITICAL: WAL is over 4x max_wal_size, something is holding it'
        WHEN sum(size) > 2 * (SELECT setting::bigint * 1024 * 1024
                              FROM pg_settings WHERE name = 'max_wal_size')
            THEN 'WARNING: WAL is over 2x max_wal_size'
        ELSE 'OK'
    END AS wal_status
FROM pg_ls_waldir();

-- Temp file activity per database (cumulative since stats reset)
SELECT
    datname AS database_name,
    temp_files,
    pg_size_pretty(temp_bytes) AS temp_written,
    stats_reset
FROM pg_stat_database
WHERE datname IS NOT NULL
ORDER BY temp_bytes DESC;

-- Temp files on disk right now
SELECT
    count(*) AS temp_files_now,
    pg_size_pretty(COALESCE(sum(size), 0)) AS temp_size_now
FROM pg_ls_tmpdir();

-- Database sizes
SELECT
    datname AS database_name,
    pg_size_pretty(pg_database_size(datname)) AS size
FROM pg_database
WHERE datallowconn
ORDER BY pg_database_size(datname) DESC;

-- Tablespace sizes
SELECT
    spcname AS tablespace_name,
    pg_size_pretty(pg_tablespace_size(oid)) AS size
FROM pg_tablespace
ORDER BY pg_tablespace_size(oid) DESC;
