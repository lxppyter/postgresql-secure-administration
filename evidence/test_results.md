# Test Results

🇬🇧 **English** | 🇹🇷 [Türkçe](test_results.tr.md)

**Environment:** PostgreSQL 18.7 in Docker, tested from pgAdmin 4
**Test date:** 2026-12-02
**Method:** Each test was run with a real login user, not as a superuser.
Expected results were written before the tests were run.
Every test that could change data was run in a transaction and rolled back.

## Summary

| Total | Passed | Failed |
| ----- | ------ | ------ |
| 17    | 17     | 0      |

## Results

| ID  | User        | Test                                                 | Expected                                                                         | Actual                                                | Status |
| --- | ----------- | ---------------------------------------------------- | -------------------------------------------------------------------------------- | ----------------------------------------------------- | ------ |
| T01 | report_user | SELECT from app.orders                               | Allowed, 50 rows counted                                                         | Allowed, 50 rows counted                              | PASS   |
| T02 | report_user | DELETE from app.orders                               | Denied: permission denied for table orders                                       | Denied: permission denied for table orders            | PASS   |
| T03 | report_user | INSERT into app.customers                            | Denied: permission denied for table customers                                    | Denied: permission denied for table customers         | PASS   |
| T04 | app_user    | INSERT into app.customers                            | Allowed                                                                          | Allowed, inserted row returned; rolled back           | PASS   |
| T05 | app_user    | UPDATE order status to 'cancelled'                   | Allowed                                                                          | Allowed, status returned as cancelled; rolled back    | PASS   |
| T06 | app_user    | DELETE from app.orders                               | Denied: permission denied for table orders                                       | Denied: permission denied for table orders            | PASS   |
| T07 | app_user    | DROP TABLE app.order_items                           | Denied: must be owner of table order_items                                       | Denied: must be owner of table order_items            | PASS   |
| T08 | app_user    | TRUNCATE app.order_items                             | Denied: permission denied for table order_items                                  | Denied: permission denied for table order_items       | PASS   |
| T09 | app_user    | CREATE TABLE in schema app                           | Denied: permission denied for schema app                                         | Denied: permission denied for schema app              | PASS   |
| T10 | report_user | SELECT from a new table created by shop_owner        | Allowed by default privileges                                                    | Allowed, count = 0                                    | PASS   |
| T11 | report_user | INSERT into the same new table                       | Denied: permission denied for table privilege_test                               | Denied: permission denied for table privilege_test    | PASS   |
| T12 | app_user    | UPDATE order status to an invalid value ('canceled') | Denied: violates check constraint orders_status_check                            | Denied: violates check constraint orders_status_check | PASS   |
| T13 | app_user    | Connect from pgAdmin with the correct password       | Allowed; system_user = scram-sha-256:app_user                                    | Allowed                                               | PASS   |
| T14 | app_user    | Connect from pgAdmin with a wrong password           | Denied: password authentication failed for user "app_user"                       | Denied                                                | PASS   |
| T15 | report_user | Successful login is logged                           | Log shows connection authenticated with scram-sha-256 and pg_hba.conf line 128   | Logged: authenticated with scram-sha-256, line 128    | PASS   |
| T16 | report_user | Permission error is logged                           | Log shows ERROR: permission denied for table orders and the failed statement     | Logged: ERROR with the failed statement               | PASS   |
| T17 | app_user    | Failed login is logged                               | Log shows FATAL: password authentication failed and the matched pg_hba.conf line | Logged: FATAL, password authentication failed         | PASS   |

## Notes

- **T05:** The first run used the misspelled value `canceled`. The CHECK constraint rejected it, and no data was changed. The test was rerun with the correct value. The first result is recorded as T12.
- **T07:** `DROP TABLE` requires table ownership. It cannot be granted to another role with `GRANT`.
- **T10–T11:** The temporary table `app.privilege_test` was created as `shop_owner` and dropped after the tests.
- **Logging setup:** `ALTER SYSTEM` cannot run inside a transaction block. Running the whole script at once in pgAdmin failed (`08_run_all_queries_error.png`), so the statements were run one by one.
- **Data check:** After the rolled-back tests, the customer count remained 20.

## Operational Checks

These are read-only health checks from [`sql/06_monitoring.sql`](../sql/06_monitoring.sql). They describe the state of the server; they are not pass/fail tests.

| Section | Check                       | Source view                     | What to look for                                          | Evidence                |
| ------- | --------------------------- | ------------------------------- | --------------------------------------------------------- | ----------------------- |
| 1       | Database size               | `pg_database_size()`            | Unexpected growth                                         | `09_database_size.png`  |
| 2       | Table sizes                 | `pg_total_relation_size()`      | Largest tables, data vs. index size                       | `09_table_sizes.png`    |
| 3       | Open sessions               | `pg_stat_activity`              | Who is connected, from where, and in which state          | `09_sessions.png`       |
| 4       | Long-running transactions   | `pg_stat_activity`              | Empty result; `idle in transaction` blocks VACUUM cleanup | `09_long_running.png`   |
| 5       | Dead tuples and VACUUM      | `pg_stat_user_tables`           | `n_dead_tup` growing while `last_autovacuum` stays empty  | `09_vacuum_stats.png`   |
| 6       | Cache hit ratio             | `pg_stat_database`              | Around 99% on a busy system                               | `09_cache_hit.png`      |

**VACUUM check:** `last_autovacuum` was set for `app.orders`, which confirms that autovacuum is running. A manual `VACUUM (VERBOSE) app.orders` was also run, and `last_vacuum` was set afterwards.

**Statistics delay:** The counters in `pg_stat_*` views are not real time. Each session sends its counters to shared memory when it becomes idle, at most once per second. A query run in the same batch as the change still shows the old value.

## Evidence

Screenshots are stored in this folder:

- `06_T01.png` to `06_T12.png`: access control tests T01–T12
- `07_*.png`: authentication checks; `07_scram_connection.png` is T13 and `07_wrong_password.png` is T14
- `08_settings_before.png`, `08_settings_after.png`: logging settings before and after the change
- `08_log_successful_login.png`: T15
- `08_log_permission_denied.png`: T16
- `08_log_failed_login.png`: T17
- `08_run_all_queries_error.png`: the ALTER SYSTEM error explained in Notes
- `09_*.png`: operational checks; `09_vacuum_verbose.png` and `09_dead_after_vacuum.png` show the manual VACUUM of `app.orders`

**T15–T17 note:** The logging settings are in [`sql/05_logging.sql`](../sql/05_logging.sql). The log was read in Docker Desktop. Log times are in UTC.
