# Learning Notes

🇬🇧 **English** | 🇹🇷 [Türkçe](LEARNING_NOTES.tr.md)

These notes turn this project into a course. Each lesson lists the topics to learn, the pitfalls that are easy to miss, and a few questions to check yourself. Work through them in order; each lesson builds on the one before.

**How to study:**

1. Read the lesson's key points.
2. Open the linked SQL file and run it in a throwaway database.
3. Answer the check questions **before** you open the answers.
4. Come back a week later and answer the questions again.

## Contents

1. [Docker setup](#1-docker-setup)
2. [Roles and users](#2-roles-and-users)
3. [Ownership](#3-ownership)
4. [Schema and constraints](#4-schema-and-constraints)
5. [Privileges (least privilege)](#5-privileges-least-privilege)
6. [Testing access control](#6-testing-access-control)
7. [Authentication](#7-authentication)
8. [Logging](#8-logging)
9. [Monitoring, MVCC and VACUUM](#9-monitoring-mvcc-and-vacuum)
10. [Operations](#10-operations)
11. [Git and publishing safely](#11-git-and-publishing-safely)

---

## 1. Docker setup

**File:** [`compose.yaml`](../compose.yaml)

**Key points**

- A **named volume** (`pgdata`) keeps the data when the container is removed and created again.
- In PostgreSQL 18 images, the volume is mounted at `/var/lib/postgresql` (not `/var/lib/postgresql/data` as in older guides).
- The port is published as `127.0.0.1:5433:5432`. `127.0.0.1` means only this computer can connect. `5433` is the host port; `5432` is the port inside the container.
- The superuser password comes from a **file** (`POSTGRES_PASSWORD_FILE` + Docker secret), not from an environment variable written in the compose file.
- The `healthcheck` with `pg_isready` tells Docker when the server is ready to accept connections.

**Pitfalls**

- ⚠️ If the secret file does not exist when the container starts, Docker creates an **empty directory** with that name. The server then fails with "superuser password is not specified". Create the file first.
- ⚠️ The `POSTGRES_PASSWORD_FILE` setting is read **only when the data directory is empty** (first start). Changing the file later does not change the password.
- ⚠️ Publishing `5432:5432` without `127.0.0.1` opens the database to the whole network.

<details>
<summary>Check yourself</summary>

1. You delete the container but keep the `pgdata` volume, then start it again. Is the data still there?
   → Yes. The data lives in the volume, not in the container.
2. You change the password in `secrets/postgres_password.txt` and restart the container. Does the `postgres` password change?
   → No. The file is read only on the first start, when the data directory is empty.

</details>

---

## 2. Roles and users

**File:** [`sql/01_roles.sql`](../sql/01_roles.sql)

**Key points**

- In PostgreSQL, a user and a group are both **roles**. A "user" is just a role with `LOGIN`.
- **Group roles** (`app_rw`, `app_ro`) are `NOLOGIN` and hold privileges. **Login roles** (`app_user`, `report_user`) get privileges by being members of a group.
- `GRANT app_rw TO app_user` makes `app_user` a member. A member **inherits** the group's privileges by default.
- Membership options in `pg_auth_members`: `inherit_option` (privileges are used automatically), `set_option` (the member may `SET ROLE` to the group), `admin_option` (the member may add others).
- Three different "who am I?" functions:
  - `session_user`: the role you logged in as.
  - `current_user`: the role whose privileges are checked now (changes with `SET ROLE`).
  - `system_user` (PG16+): how you authenticated, for example `scram-sha-256:app_user`.

**Pitfalls**

- ⚠️ Never grant table privileges to a login user directly. When a second user arrives, you must repeat every grant, and audits get harder.
- ⚠️ `\du` in psql or a role list in pgAdmin shows membership, not table privileges. Check privileges with `has_table_privilege()`.

<details>
<summary>Check yourself</summary>

1. `app_user` logs in and runs `SET ROLE app_rw;`. What do `session_user` and `current_user` return?
   → `session_user` = `app_user`, `current_user` = `app_rw`.
2. A new reporting user joins. What is the smallest correct change?
   → `CREATE ROLE new_user LOGIN IN ROLE app_ro;` and set the password in pgAdmin.

</details>

---

## 3. Ownership

**File:** [`sql/02_schema.sql`](../sql/02_schema.sql)

**Key points**

- The **owner** of a table can `DROP` it, `ALTER` it and grant privileges on it. These owner rights **cannot be granted** to another role with `GRANT`.
- In this project the schema and tables are owned by `shop_owner`, a `NOLOGIN` role. The application user is not the owner, so even a stolen application password cannot drop or change the tables.
- `CREATE SCHEMA app AUTHORIZATION shop_owner` creates the schema with that owner.
- `SET ROLE shop_owner` before `CREATE TABLE` makes `shop_owner` the owner of the new tables. `RESET ROLE` switches back.

**Pitfalls**

- ⚠️ `DROP TABLE` by a non-owner gives `must be owner of table ...`, not `permission denied`. The message tells you that ownership, not a grant, is missing.
- ⚠️ If you forget `SET ROLE` and create a table as `postgres`, the table is owned by `postgres` and default privileges do not apply (see lesson 5).

<details>
<summary>Check yourself</summary>

1. Can you `GRANT DROP ON app.orders TO app_rw`?
   → No. There is no DROP privilege; dropping requires ownership.
2. Why is it safer for the table owner to be a `NOLOGIN` role?
   → Nobody can log in as the owner, and the role that does log in (the application) cannot drop or alter the tables.

</details>

---

## 4. Schema and constraints

**Files:** [`sql/02_schema.sql`](../sql/02_schema.sql), [`sql/03_sample_data.sql`](../sql/03_sample_data.sql)

**Key points**

- **Constraints** protect data even when the application has a bug: `PRIMARY KEY`, `FOREIGN KEY` (`REFERENCES`), `UNIQUE`, `NOT NULL`, `CHECK`.
- `GENERATED ALWAYS AS IDENTITY` is the modern replacement for `serial`. Roles that insert rows need **no** sequence privileges.
- `numeric(12,2)` stores money exactly; never use `float` for money.
- `generate_series` creates repeatable test data without writing hundreds of `INSERT` lines.
- `example.com` is reserved for examples; test emails there never reach a real person.
- An **ERD** (see README) should show the rules the database enforces, not business wishes. A `NOT NULL` foreign key means "exactly one".

**Pitfalls**

- ⚠️ A typo in a value (`'canceled'` instead of `'cancelled'`) is rejected by the `CHECK` constraint. This is the constraint doing its job.
- ⚠️ Identity values are **not** given back on `ROLLBACK`. Gaps in `id` values are normal.
- ⚠️ The schema allows an order with no items. If the business needs "at least one item", a plain constraint cannot enforce it.

<details>
<summary>Check yourself</summary>

1. You run `BEGIN; INSERT ...; ROLLBACK;` and then insert again. Is the new `id` one higher than the last committed row?
   → Not necessarily. The rolled-back insert used up an identity value.
2. What does `customer_id bigint NOT NULL REFERENCES app.customers (id)` guarantee?
   → Every order belongs to exactly one existing customer.

</details>

---

## 5. Privileges (least privilege)

**File:** [`sql/04_privileges.sql`](../sql/04_privileges.sql)

**Key points**

- **Least privilege:** each role gets only what its job needs.
- To reach a table, a role needs permission at **three layers**, checked in this order:
  1. Database: `CONNECT`
  2. Schema: `USAGE`
  3. Table: `SELECT`, `INSERT`, `UPDATE`, `DELETE`, ...
- `PUBLIC` means every role. By default every role can `CONNECT` to a new database and create `TEMPORARY` tables. `REVOKE ALL ON DATABASE shopdb FROM PUBLIC` removes that.
- `GRANT ... ON ALL TABLES IN SCHEMA` applies only to tables that **exist now**.
- `ALTER DEFAULT PRIVILEGES FOR ROLE shop_owner IN SCHEMA app` applies to tables that `shop_owner` **creates in the future**.
- The application gets no `DELETE`: orders are cancelled, not deleted, so history is kept.
- Check privileges with functions instead of guessing: `has_database_privilege`, `has_schema_privilege`, `has_table_privilege`.

**Pitfalls**

- ⚠️ Default privileges run **only at creation time** and **only for the role named in `FOR ROLE`**. A table created by `postgres` gets nothing. Changing its owner later does not trigger the rule either; grant explicitly.
- ⚠️ When a table's owner changes, existing grants are kept (they become grants by the new owner). If there were none, there is nothing to carry over.
- ⚠️ `IN SCHEMA ... ON TABLES` in `ALTER DEFAULT PRIVILEGES` uses the plural object type; `GRANT ... ON TABLE app.x` is for one table.
- ⚠️ Do not fix a permission error by granting more than the role needs.

<details>
<summary>Check yourself</summary>

1. `postgres` creates `app.coupons`, then runs `ALTER TABLE app.coupons OWNER TO shop_owner;` and nothing else. Can `report_user` read it?
   → No. The table had no grants, and default privileges are not applied when the owner changes.
2. A user has `SELECT` on a table but gets `permission denied for schema app`. What is missing?
   → `USAGE` on the schema.

</details>

---

## 6. Testing access control

**File:** [`evidence/test_results.md`](../evidence/test_results.md)

**Key points**

- Test as the **real login users**, never as a superuser. A superuser passes every privilege check, so the test would prove nothing.
- Write the **expected result before** running the test.
- Include **negative tests**: operations that must be denied. Most security bugs are things that should fail but succeed.
- Run every test that changes data inside `BEGIN; ... ROLLBACK;`.
- Record the exact error message. `permission denied`, `must be owner` and `violates check constraint` point to three different causes.

**Pitfalls**

- ⚠️ A test without a written expected result cannot fail; you will read any result as "fine".
- ⚠️ Take the screenshot at the moment you run the test. Re-running everything later costs time.

<details>
<summary>Check yourself</summary>

1. Why is a test run as `postgres` useless for checking `app_user`'s privileges?
   → A superuser bypasses privilege checks.
2. `app_user` runs `TRUNCATE app.order_items`. What do you expect, and why?
   → Denied (`permission denied`), because `TRUNCATE` was not granted.

</details>

---

## 7. Authentication

**Key points**

- `pg_hba.conf` rules are read **top to bottom**; the **first matching line** decides the method. There is no fall-through.
- `trust` means no password. The official Docker image uses `trust` for connections inside the container and `scram-sha-256` for the rest (`host all all all scram-sha-256`).
- Connections from pgAdmin on Windows arrive from the Docker gateway (for example `172.18.0.1`), so they match the `scram-sha-256` line.
- **SCRAM-SHA-256** vs **md5**: with md5, a stolen hash can be used to log in directly (pass-the-hash). A SCRAM verifier cannot be used to log in. Weak passwords can still be guessed offline from a stolen verifier.
- `password_encryption = scram-sha-256` decides how new passwords are stored.
- `system_user` shows the method used: `scram-sha-256:app_user`.

**Pitfalls**

- ⚠️ `pg_authid.rolpassword` holds the verifier. Never show the full value on screen; `left(rolpassword, 14)` shows only the method.
- ⚠️ Setting a password with `ALTER ROLE ... PASSWORD '...'` in a SQL file puts the password in the file. Set passwords in the pgAdmin dialog.
- ⚠️ A password is checked **only when a connection opens**. Changing it does not close sessions that are already open.

<details>
<summary>Check yourself</summary>

1. pg_hba.conf has `host all all 0.0.0.0/0 trust` on line 100 and `host all all all scram-sha-256` on line 128. A remote client connects. Which method is used?
   → `trust` (line 100 matches first).
2. Why is a leaked SCRAM verifier less dangerous than a leaked md5 hash?
   → The SCRAM verifier cannot be used to log in directly; the md5 hash can.

</details>

---

## 8. Logging

**File:** [`sql/05_logging.sql`](../sql/05_logging.sql)

**Key points**

- `ALTER SYSTEM` writes settings to `postgresql.auto.conf`, which overrides `postgresql.conf`.
- `pg_reload_conf()` applies settings whose `context` in `pg_settings` is `sighup`. Settings with context `superuser-backend` (such as `log_connections`) apply to new sessions after a reload. Settings with context `postmaster` need a restart; `pending_restart` shows them.
- PostgreSQL 18: `log_connections = 'on'` means `receipt,authentication,authorization`.
- `log_line_prefix = '%m [%p] user=%u db=%d client=%h '` adds time, process ID, user, database and client address to each line. Without it, a log line does not tell you **who** and **from where**.
- What to look for:
  - Successful login: `connection authenticated ... method=scram-sha-256 ... line 128`
  - Failed login: `FATAL: password authentication failed for user ...`
  - Permission error: `ERROR: permission denied for table ...` followed by `STATEMENT: ...`

**Pitfalls**

- ⚠️ `ALTER SYSTEM` cannot run inside a transaction block. pgAdmin sends a multi-statement selection as one transaction, so run each statement on its own.
- ⚠️ Do not use `log_statement = 'all'`: it writes every statement, including `ALTER ROLE ... PASSWORD`, to the log.
- ⚠️ A **failed** statement is logged with its full text (`STATEMENT:` line). A failed `ALTER ROLE ... PASSWORD` would leak the password into the log.
- ⚠️ Docker Desktop shows log times in UTC.

<details>
<summary>Check yourself</summary>

1. You change `log_line_prefix` and run `SELECT pg_reload_conf();`. Do you need a restart?
   → No. Its context is `sighup`.
2. The log shows 300 failed logins for `app_user`, every 10 seconds, from the application server's address, one day after a password change. Most likely cause?
   → The application still uses the old password for new connections.

</details>

---

## 9. Monitoring, MVCC and VACUUM

**File:** [`sql/06_monitoring.sql`](../sql/06_monitoring.sql)

**Key points**

- Main views: `pg_stat_activity` (sessions), `pg_stat_user_tables` (rows and VACUUM history), `pg_stat_database` (per-database counters).
- **MVCC:** `UPDATE` writes a new row version; `DELETE` marks the row. Old versions stay for transactions that may still read them. Versions nobody can see anymore are **dead tuples**.
- A **rolled-back** `UPDATE` also leaves dead tuples: the new versions were already written.
- **VACUUM** makes dead-tuple space reusable. **autovacuum** runs it when dead tuples exceed `autovacuum_vacuum_threshold + autovacuum_vacuum_scale_factor × rows` (by default 50 + 20%).
- Session states: `active`, `idle`, `idle in transaction`, `idle in transaction (aborted)`.
- `pg_cancel_backend(pid)` stops the running **query**; `pg_terminate_backend(pid)` closes the **session** and rolls back its transaction.

**Pitfalls**

- ⚠️ `pg_stat_*` counters are **not real time**. A session sends its counters when it becomes idle, at most once per second. A query in the same batch as the change shows the old value. `VACUUM (VERBOSE)` output is exact.
- ⚠️ An `idle in transaction` session blocks VACUUM from removing rows it might still see, and keeps its locks.
- ⚠️ `pg_cancel_backend` does nothing to an `idle in transaction` session: there is no running query.
- ⚠️ `VACUUM` cannot run inside a transaction block.
- ⚠️ `VACUUM FULL` rewrites the table and locks it against reads and writes; avoid it during working hours.

<details>
<summary>Check yourself</summary>

1. `orders` has 50 rows. You run `BEGIN; UPDATE app.orders SET status = status; ROLLBACK;`. How many dead tuples were created?
   → 50.
2. A session has been `idle in transaction` for 20 minutes. You run `pg_cancel_backend` on it. What is its state afterwards?
   → Still `idle in transaction`.

</details>

---

## 10. Operations

**File:** [`docs/RUNBOOK.md`](RUNBOOK.md)

**Key points**

- A runbook is "if this happens, do these steps". It is read at 3 a.m., so steps must be short and in order.
- Rules: look before you change; prefer the reversible action; verify with a query; write down what you did; never write passwords anywhere.
- **Offboarding order:** `ALTER ROLE ... NOLOGIN` → terminate open sessions → verify → later, after approval: `REASSIGN OWNED`, `DROP OWNED`, `DROP ROLE`.
- **Password rotation** needs the application to switch at the same time.

**Pitfalls**

- ⚠️ `NOLOGIN` blocks only **new** connections. Open sessions keep working until you terminate them.
- ⚠️ `REASSIGN OWNED` and `DROP OWNED` work only in the **current database**. Run them in every database where the role has objects or privileges.

<details>
<summary>Check yourself</summary>

1. Why `NOLOGIN` first instead of `DROP ROLE`?
   → It is reversible and takes effect at once; `DROP ROLE` is permanent and fails while the role still owns objects or holds privileges.

</details>

---

## 11. Git and publishing safely

**Key points**

- Small commits, one topic each, with a clear summary and description.
- `.gitignore` keeps `secrets/`, `.env`, dumps and backups out of Git from the start.
- `.gitattributes` with `* text=auto eol=lf` avoids Windows/Linux line-ending noise.
- Before a repository goes public, scan the **whole history**, not just the current files.

**Pitfalls**

- ⚠️ Deleting a secret in a new commit does not remove it from history. A leaked secret must be **rotated** first, then the history rewritten. A leaked secret cannot be taken back, only made useless.
- ⚠️ Screenshots can leak secrets too. Check them before committing.

<details>
<summary>Check yourself</summary>

1. A password file was committed in commit 3 and deleted in commit 5. Is it safe to make the repository public?
   → No. It is still in commit 3. Change the password, then rewrite the history.

</details>
