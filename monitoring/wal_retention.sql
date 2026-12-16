/*
 * Script: wal_retention.sql
 * Purpose: Find what is holding WAL in pg_wal (replication slots and settings)
 *
 * Usage:
 *   psql -d database_name -f monitoring/wal_retention.sql
 *
 * Requirements:
 *   - PostgreSQL 15+
 *   - Privileges: pg_monitor role or superuser
 *
 * Output:
 *   - WAL retention settings (max_slot_wal_keep_size, wal_keep_size, max_wal_size)
 *   - Every replication slot with the WAL it retains, largest first
 *   - A status verdict per slot
 *
 * Notes:
 *   - An inactive slot holds WAL from its restart_lsn forward, indefinitely.
 *     Classic case: a logical slot left behind by a stopped CDC connector.
 *   - max_slot_wal_keep_size = -1 (the default) means no limit, so a stuck
 *     slot can fill the disk.
 *   - wal_status: reserved = normal, extended = slots hold more than
 *     max_wal_size, unreserved = about to be lost, lost = slot is unusable.
 *   - Slots named _cnpg_* are managed by CloudNativePG for its replicas. A
 *     replica that is down holds WAL on the primary.
 *   - Drop a slot (pg_drop_replication_slot) only after you know who owned it.
 *     Its consumer has to start over.
 *   - On a standby, retained WAL is measured against the replay position.
 */
\ir ../lib/preflight.sql
DO $preflight$ BEGIN PERFORM pg_temp.pgtools_check('pg_monitor', NULL); END $preflight$;

-- Settings that control WAL retention
SELECT name, setting, unit,
       CASE WHEN name = 'max_slot_wal_keep_size' AND setting = '-1'
            THEN 'WARNING: no cap, a stuck slot can fill the disk'
            ELSE '' END AS note
FROM pg_settings
WHERE name IN ('max_slot_wal_keep_size', 'wal_keep_size', 'max_wal_size',
               'min_wal_size', 'wal_segment_size')
ORDER BY name;

-- Slots and the WAL they retain
WITH cur AS (
    SELECT CASE WHEN pg_is_in_recovery()
                THEN pg_last_wal_replay_lsn()
                ELSE pg_current_wal_lsn() END AS lsn
)
SELECT
    s.slot_name,
    s.slot_type,
    s.database,
    s.active,
    s.wal_status,
    s.restart_lsn,
    pg_size_pretty(pg_wal_lsn_diff(cur.lsn, s.restart_lsn)) AS retained_wal,
    pg_size_pretty(s.safe_wal_size) AS safe_wal_size_remaining,
    CASE
        WHEN s.wal_status = 'lost'
            THEN 'CRITICAL: slot is lost, consumer must resync'
        WHEN NOT s.active AND pg_wal_lsn_diff(cur.lsn, s.restart_lsn) > 10 * 1024^3
            THEN 'CRITICAL: inactive slot retaining over 10 GB'
        WHEN NOT s.active AND pg_wal_lsn_diff(cur.lsn, s.restart_lsn) > 1024^3
            THEN 'WARNING: inactive slot retaining over 1 GB'
        WHEN s.wal_status IN ('extended', 'unreserved')
            THEN 'WARNING: slot holds more than max_wal_size'
        WHEN NOT s.active
            THEN 'INFO: inactive slot'
        ELSE 'OK'
    END AS slot_status,
    CASE WHEN s.slot_name LIKE '\_cnpg\_%' THEN 'CloudNativePG replica slot' ELSE '' END AS managed_by
FROM pg_replication_slots s, cur
ORDER BY pg_wal_lsn_diff(cur.lsn, s.restart_lsn) DESC NULLS LAST;
