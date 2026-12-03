-- =====================================================================
-- 05_logging.sql
-- Purpose: Log connections and disconnections, and show the user,
--          database and client address on every log line.
-- Run in:  an admin connection (requires a superuser).
-- IMPORTANT: Run each ALTER SYSTEM statement on its own.
--            Select the line and run only the selection (F5).
--            ALTER SYSTEM cannot run inside a transaction block.
-- Turkish version with learning notes: sql/tr/05_logging.sql
-- =====================================================================

-- 1) Log connection attempts, authentication and authorization.
--    In PostgreSQL 18, 'on' means 'receipt,authentication,authorization'.
ALTER SYSTEM SET log_connections = 'on';

-- 2) When a connection closes, log the user and the session length.
ALTER SYSTEM SET log_disconnections = 'on';

-- 3) Add the time, process ID, user, database and client address to every log line.
ALTER SYSTEM SET log_line_prefix = '%m [%p] user=%u db=%d client=%h ';

-- 4) Reload the settings without stopping the server.
SELECT pg_reload_conf();
