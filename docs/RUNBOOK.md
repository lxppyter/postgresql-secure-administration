# Operations Runbook

🇬🇧 **English** | 🇹🇷 [Türkçe](RUNBOOK.tr.md)

Step-by-step procedures for common situations on the `shopdb` server.

**Default connection:** pgAdmin 4, user `postgres`, database `shopdb`, unless a step says otherwise.

**Rules for every procedure:**

1. Look before you change. Run the read-only check first.
2. Prefer the reversible action (for example `NOLOGIN` before `DROP ROLE`).
3. Verify the result with a query.
4. Write down what you did and when.
5. Never put a password in a SQL file, a screenshot or a ticket.

## Contents

1. [Daily health check](#1-daily-health-check)
2. [Add a new login user](#2-add-a-new-login-user)
3. [Remove a user's access](#3-remove-a-users-access)
4. [Rotate a password](#4-rotate-a-password)
5. [A user reports "permission denied"](#5-a-user-reports-permission-denied)
6. [Many failed logins in the log](#6-many-failed-logins-in-the-log)
7. [Long-running query or idle transaction](#7-long-running-query-or-idle-transaction)
8. [Dead tuples keep growing](#8-dead-tuples-keep-growing)
9. [A table was created with the wrong owner](#9-a-table-was-created-with-the-wrong-owner)

---

## 1. Daily health check

**When:** Every working day.

Run each section of [`sql/06_monitoring.sql`](../sql/06_monitoring.sql) on its own.

| Section | Normal                               | Action if not normal                         |
| ------- | ------------------------------------ | -------------------------------------------- |
| 1, 2    | Size changes slowly                  | Find the table that grew and ask why         |
| 3       | Only known users and addresses       | Unknown user or address: see procedure 6     |
| 4       | Empty result                         | See procedure 7                              |
| 5       | `last_autovacuum` is recent          | See procedure 8                              |
| 6       | Around 99% on a busy system          | Note the trend; investigate if it keeps dropping |

---

## 2. Add a new login user

**When:** A new application or a new reporting user needs access.

Add the user to a group role. Never grant table privileges to a login user directly.

```sql
-- Read-only user: member of app_ro
CREATE ROLE new_report_user LOGIN IN ROLE app_ro;

-- Application user: member of app_rw
-- CREATE ROLE new_app_user LOGIN IN ROLE app_rw;
```

Set the password in pgAdmin: **Login/Group Roles → new_report_user → Properties → Definition → Password**.

**Verify:**

```sql
SELECT has_database_privilege('new_report_user', 'shopdb', 'CONNECT')     AS can_connect,
       has_schema_privilege('new_report_user', 'app', 'USAGE')             AS can_use_schema,
       has_table_privilege('new_report_user', 'app.orders', 'SELECT')      AS can_read,
       has_table_privilege('new_report_user', 'app.orders', 'INSERT')      AS can_insert;
```

Expected for a read-only user: `true, true, true, false`.

---

## 3. Remove a user's access

**When:** A person leaves, or an application is retired.

**Step 1: Block new logins.** This is reversible with `ALTER ROLE ... LOGIN`.

```sql
ALTER ROLE report_user NOLOGIN;
```

**Step 2: Close the user's open sessions.** `NOLOGIN` does not end sessions that are already open.

```sql
SELECT pg_terminate_backend(pid)
FROM pg_stat_activity
WHERE usename = 'report_user';
```

**Step 3: Verify.**

```sql
SELECT rolname, rolcanlogin FROM pg_roles WHERE rolname = 'report_user';
-- Expected: rolcanlogin = false

SELECT count(*) FROM pg_stat_activity WHERE usename = 'report_user';
-- Expected: 0
```

**Step 4 (later, after approval): Drop the role.**

```sql
REASSIGN OWNED BY report_user TO shop_owner;  -- move any objects it owns
DROP OWNED BY report_user;                    -- remove its remaining privileges
DROP ROLE report_user;
```

`REASSIGN OWNED` and `DROP OWNED` work only in the current database. Run them in every database where the role has objects or privileges.

---

## 4. Rotate a password

**When:** On a schedule, or when a password may have leaked.

1. Agree on a time with the application owner. The application must get the new password at the same time.
2. In pgAdmin: **Login/Group Roles → app_user → Properties → Definition → Password**. Enter the new password.
3. Update the application configuration and restart its connections.
4. Verify in the log: new logins show `connection authenticated` for the user.

**Expect:** If the application still uses the old password, the log shows repeated `password authentication failed` from the application server address. This is a configuration problem, not an attack (see procedure 6).

The password is checked only when a connection is opened. Sessions that are already open are not closed when the password changes.

---

## 5. A user reports "permission denied"

**When:** An application or report gets a permission error.

PostgreSQL checks access in layers. Find the first layer that says `false`.

```sql
-- Replace the user and table names
SELECT has_database_privilege('app_user', 'shopdb', 'CONNECT')            AS l1_connect,
       has_schema_privilege('app_user', 'app', 'USAGE')                    AS l2_schema,
       has_table_privilege('app_user', 'app.orders', 'SELECT')             AS l3_select,
       has_table_privilege('app_user', 'app.orders', 'INSERT')             AS l3_insert,
       has_table_privilege('app_user', 'app.orders', 'UPDATE')             AS l3_update,
       has_table_privilege('app_user', 'app.orders', 'DELETE')             AS l3_delete;
```

```sql
-- Is the user in the right group?
SELECT g.rolname AS group_role
FROM pg_auth_members AS m
JOIN pg_roles AS u ON u.oid = m.member
JOIN pg_roles AS g ON g.oid = m.roleid
WHERE u.rolname = 'app_user';
```

| Finding                                     | Likely cause                                   | Fix                                           |
| ------------------------------------------- | ---------------------------------------------- | --------------------------------------------- |
| No group role                               | User was created without `IN ROLE`             | `GRANT app_rw TO app_user;`                   |
| `l3_*` false only on a new table            | Table was not created by `shop_owner`          | Procedure 9                                   |
| `l3_delete` false for `app_user`            | **By design.** The application cancels orders instead of deleting them | No change; explain the design |
| Error says `must be owner`                  | `DROP`/`ALTER` need ownership, not a grant     | Run the change as `shop_owner`, not the app   |

Do not fix a permission error by granting more than the role needs.

---

## 6. Many failed logins in the log

**When:** The log shows many `FATAL: password authentication failed` lines.

1. Open the container log in Docker Desktop and search for `password authentication failed`.
2. Read `user=` and `client=` on each line (from `log_line_prefix`).
3. Decide:

| `client=` address                  | Pattern                                       | Most likely                          | Action                                                   |
| ---------------------------------- | --------------------------------------------- | ------------------------------------ | -------------------------------------------------------- |
| Known application server           | Same user, regular interval                   | Old password in the application      | Procedure 4, step 3                                      |
| Unknown address                    | Many attempts, often different user names     | Password guessing (brute force)      | Block the address in `pg_hba.conf` or the firewall; rotate the targeted password |

In this lab the port is published only on `127.0.0.1`, so other machines cannot reach the server.

---

## 7. Long-running query or idle transaction

**When:** Section 4 of the health check returns rows.

**Step 1: Look.**

```sql
SELECT pid, usename, state,
       now() - xact_start AS transaction_age,
       pg_blocking_pids(pid) AS blocked_by,
       left(query, 60)       AS query
FROM pg_stat_activity
WHERE datname = 'shopdb'
  AND state IN ('active', 'idle in transaction')
  AND pid <> pg_backend_pid()
ORDER BY xact_start;
```

**Step 2: Choose the smallest action.**

| State                   | Action                    | Effect                                                     |
| ----------------------- | ------------------------- | ---------------------------------------------------------- |
| `active`                | `pg_cancel_backend(pid)`  | Stops the current query; the session stays connected      |
| `idle in transaction`   | `pg_terminate_backend(pid)` | Closes the session; its open transaction is rolled back  |

```sql
SELECT pg_cancel_backend(12345);     -- replace with the real pid
SELECT pg_terminate_backend(12345);  -- only if cancel is not enough
```

`pg_cancel_backend` does nothing to an idle session, because there is no running query to stop. If an `active` query inside a transaction is cancelled, the session moves to `idle in transaction (aborted)`; the transaction is still not finished.

**Step 3:** Tell the application owner. An `idle in transaction` session is usually a code bug (a missing `COMMIT` or `ROLLBACK`).

**Prevention (not set in this lab):** `idle_in_transaction_session_timeout` closes such sessions automatically.

---

## 8. Dead tuples keep growing

**When:** Section 5 shows high `n_dead_tup` and an old or empty `last_autovacuum`.

1. Run procedure 7 first. A long open transaction stops VACUUM from removing rows.
2. Run a manual VACUUM on the table, on its own (not inside `BEGIN`):

```sql
VACUUM (VERBOSE) app.orders;
```

3. Check the `Messages` tab for `tuples: N removed`, then run section 5 again after a few seconds. The `pg_stat` counters are not real time.

**Do not** use `VACUUM FULL` during working hours. It rewrites the table and locks it against all reads and writes until it finishes.

---

## 9. A table was created with the wrong owner

**When:** A new table is not visible to `report_user` or `app_user`.

Default privileges apply only to tables created by `shop_owner`. A table created by `postgres` gets no automatic grants.

**Find it:**

```sql
SELECT tablename, tableowner
FROM pg_tables
WHERE schemaname = 'app'
  AND tableowner <> 'shop_owner';
-- Expected: no rows
```

**Fix it:** Default privileges do not apply after the fact, so grant explicitly.

```sql
ALTER TABLE app.new_table OWNER TO shop_owner;
GRANT SELECT ON app.new_table TO app_ro;
GRANT SELECT, INSERT, UPDATE ON app.new_table TO app_rw;
```

Existing grants are kept when the owner changes; they become grants made by the new owner. If there were no grants, there is nothing to carry over.

**Prevention:** Create tables after `SET ROLE shop_owner;`, as in [`sql/02_schema.sql`](../sql/02_schema.sql).
