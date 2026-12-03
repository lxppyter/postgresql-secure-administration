-- =====================================================================
-- 06_monitoring.sql
-- Purpose: Basic health checks that a DBA runs every day.
--          This file changes no data; it only reads.
-- Run in:  shopdb database, as the postgres user.
-- Usage:   Select each section and run it on its own (F5).
-- Turkish version with learning notes: sql/tr/06_monitoring.sql
--
-- Sources (PostgreSQL's own statistics views):
--   pg_stat_activity    -> sessions that are open right now
--   pg_stat_user_tables -> row and VACUUM statistics per table
--   pg_stat_database    -> general counters per database
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1) DATABASE SIZE
-- Checked to notice growth before the disk fills up.
-- pg_size_pretty turns a byte count into a readable value such as "8 MB".
-- ---------------------------------------------------------------------
SELECT current_database()                                   AS database_name,
       pg_size_pretty(pg_database_size(current_database())) AS size;


-- ---------------------------------------------------------------------
-- 2) TABLE SIZES
-- The total size of a table on disk has three parts:
--   table data + indexes + TOAST (separate storage for large values)
-- pg_total_relation_size adds them all up.
-- ---------------------------------------------------------------------
SELECT c.relname                                     AS table_name,
       pg_size_pretty(pg_relation_size(c.oid))       AS data,
       pg_size_pretty(pg_indexes_size(c.oid))        AS indexes,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total
FROM pg_class AS c
JOIN pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname = 'app'
  AND c.relkind = 'r'                -- r = ordinary table
ORDER BY pg_total_relation_size(c.oid) DESC;


-- ---------------------------------------------------------------------
-- 3) OPEN SESSIONS
-- Who is connected, from where, and what are they doing now?
-- state values:
--   active              -> running a query right now
--   idle                -> connected but doing nothing
--   idle in transaction -> a transaction was left open (watch out!)
-- Note: A non-superuser cannot see other users' query text;
--       the query column shows <insufficient privilege>.
-- regexp_replace turns a multi-line query text into one line.
-- ---------------------------------------------------------------------
SELECT pid,
       usename                    AS user_name,
       application_name           AS application,
       client_addr                AS client,
       state,
       now() - backend_start      AS session_age,
       left(regexp_replace(query, '\s+', ' ', 'g'), 60) AS last_query
FROM pg_stat_activity
WHERE datname = 'shopdb'
ORDER BY backend_start;


-- ---------------------------------------------------------------------
-- 4) LONG-RUNNING QUERIES AND TRANSACTIONS LEFT OPEN
-- Lists active queries running longer than 5 minutes and sessions
-- that have been "idle in transaction" for a long time.
-- An open transaction stops VACUUM from removing old rows
-- and keeps holding its locks.
-- Normally this query returns no rows.
-- ---------------------------------------------------------------------
SELECT pid,
       usename                    AS user_name,
       state,
       now() - xact_start         AS transaction_age,
       left(regexp_replace(query, '\s+', ' ', 'g'), 60) AS query
FROM pg_stat_activity
WHERE datname = 'shopdb'
  AND state IN ('active', 'idle in transaction')
  AND xact_start < now() - interval '5 minutes'
ORDER BY xact_start;


-- ---------------------------------------------------------------------
-- 5) DEAD TUPLES AND VACUUM STATUS
-- In PostgreSQL, UPDATE and DELETE do not remove the old row at once.
-- The old row stays as a "dead tuple" (MVCC).
-- VACUUM makes that space reusable.
-- autovacuum does this automatically; here we check that it runs.
--   n_live_tup      -> number of live rows (estimate)
--   n_dead_tup      -> number of dead rows waiting to be cleaned up
--   last_vacuum     -> last manual VACUUM
--   last_autovacuum -> last autovacuum run
-- ---------------------------------------------------------------------
SELECT relname                    AS table_name,
       n_live_tup                 AS live_rows,
       n_dead_tup                 AS dead_rows,
       last_vacuum,
       last_autovacuum,
       last_analyze,
       last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'app'
ORDER BY n_dead_tup DESC;


-- ---------------------------------------------------------------------
-- 6) CACHE HIT RATIO
-- What percentage of the blocks read came from memory (shared_buffers)?
--   blks_hit  -> found in memory
--   blks_read -> read from disk (or from the operating system cache)
-- On real systems it is usually expected to be above 99%.
-- On a small lab database the counts are low, so the ratio can jump around.
-- ---------------------------------------------------------------------
SELECT datname                    AS database_name,
       blks_hit,
       blks_read,
       round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) AS cache_hit_pct
FROM pg_stat_database
WHERE datname = 'shopdb';
