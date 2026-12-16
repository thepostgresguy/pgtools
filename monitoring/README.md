# PostgreSQL Monitoring Scripts

For complete documentation, see [docs/monitoring.md](../docs/monitoring.md) or visit the [online documentation](https://gmartinez-dbai.github.io/pgtools/monitoring).

## Quick Reference

This directory contains essential monitoring scripts for PostgreSQL:

- `bloating.sql` - Table and index bloat detection
- `buffer_troubleshoot.sql` - Buffer pool analysis
- `connection_pools.sql` - Connection pooling efficiency
- `disk_full_risk.sql` - WAL on disk, temp file activity and database sizes
- `locks.sql` - Lock monitoring and analysis
- `postgres_locking_blocking.sql` - Blocking query identification
- `replication.sql` - Replication status and lag monitoring
- `txid.sql` - Transaction ID monitoring
- `wal_archiver.sql` - WAL archiving health and unarchived backlog
- `wal_retention.sql` - Replication slots and settings that hold WAL

For detailed usage, examples, and workflows, please refer to the complete documentation linked above.
