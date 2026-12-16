/*
 * Script: wal_archiver.sql
 * Purpose: Detect broken or lagging WAL archiving before pg_wal fills the disk
 *
 * Usage:
 *   psql -d database_name -f monitoring/wal_archiver.sql
 *
 * Requirements:
 *   - PostgreSQL 15+
 *   - Privileges: pg_monitor role or superuser
 *
 * Output:
 *   - Archiving configuration (archive_mode, archive_command / archive_library)
 *   - Archiver counters and last success / last failure
 *   - A status verdict: OK, WARNING or CRITICAL
 *   - Estimated WAL segments waiting to be archived (pg_wal/archive_status)
 *
 * Notes:
 *   - When archiving fails, Postgres keeps every unarchived WAL segment and
 *     retries. The application sees nothing, but pg_wal grows at the full
 *     write rate until the volume is full and Postgres stops.
 *   - If last_failed_time is newer than last_archived_time, archiving is
 *     broken right now.
 *   - Typical causes: rotated credentials for the backup bucket, unreachable
 *     object store, full or missing archive destination, bad archive_command.
 *   - Never delete files from pg_wal by hand to recover space.
 *   - Counters reset on pg_stat_reset_shared('archiver') and on crash recovery.
 */
\ir ../lib/preflight.sql
DO $preflight$ BEGIN PERFORM pg_temp.pgtools_check('pg_monitor', NULL); END $preflight$;

-- Archiving configuration
SELECT name, setting
FROM pg_settings
WHERE name IN ('archive_mode', 'archive_command', 'archive_library',
               'archive_timeout', 'wal_level')
ORDER BY name;

-- Archiver status and verdict
SELECT
    archived_count,
    last_archived_wal,
    last_archived_time,
    failed_count,
    last_failed_wal,
    last_failed_time,
    CASE
        WHEN current_setting('archive_mode') = 'off'
            THEN 'INFO: archiving is disabled (archive_mode = off)'
        WHEN last_failed_time IS NOT NULL
             AND (last_archived_time IS NULL OR last_failed_time > last_archived_time)
            THEN 'CRITICAL: archiving is failing now (last failure is newer than last success)'
        WHEN last_archived_time IS NULL
            THEN 'WARNING: nothing archived since stats reset'
        WHEN now() - last_archived_time > interval '1 hour'
            THEN 'WARNING: no WAL archived in over 1 hour (may be idle, check write activity)'
        ELSE 'OK: archiving is succeeding'
    END AS archiver_status,
    now() - last_archived_time AS time_since_last_archive,
    stats_reset
FROM pg_stat_archiver;

-- WAL segments waiting to be archived (.ready files in pg_wal/archive_status)
SELECT
    count(*) AS segments_waiting_to_archive,
    pg_size_pretty(
        count(*)
        * (SELECT setting::bigint FROM pg_settings WHERE name = 'wal_segment_size')
    ) AS approx_unarchived_wal
FROM pg_ls_archive_statusdir()
WHERE name LIKE '%.ready';
