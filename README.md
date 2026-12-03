# PostgreSQL Secure Administration

🇬🇧 **English** | 🇹🇷 [Türkçe](README.tr.md)

A hands-on lab project in which I set up a PostgreSQL 18 server in Docker and manage it as a junior DBA: roles, ownership, least-privilege access, authentication and routine checks.

> **Status:** Complete. Roles, schema, sample data, least-privilege access, authentication checks, logging, monitoring queries, an operations runbook and an entity-relationship diagram are in place; 17 of 17 tests passed.
>
> This is a personal lab project, not production experience. All data is synthetic.
>
> **Language note:** The SQL files in [`sql/`](sql/) are commented in English. Copies with Turkish learning notes are in [`sql/tr/`](sql/tr/); their code is identical. The screenshots in `evidence/` were taken earlier, from a Turkish pgAdmin setup, so some column names in them are Turkish (for example `olu_satir` = `dead_rows`). The sample data values (names, cities, products) are Turkish on purpose.

> 📚 **Learning from this project?** Start with the [Learning Notes](docs/LEARNING_NOTES.md): 11 lessons with key points, pitfalls and check questions.

## 1. Summary

| Area           | What this project shows                                                  |
| -------------- | ------------------------------------------------------------------------ |
| Deployment     | PostgreSQL 18 runs in Docker with persistent storage.                    |
| Roles          | Group roles and login users are separated.                               |
| Ownership      | Tables are owned by a role that cannot log in.                           |
| Data integrity | Primary keys, foreign keys, `CHECK`, `NOT NULL` and `UNIQUE` constraints |
| Access control | Least-privilege grants and default privileges for future tables          |
| Authentication | Passwords stored as SCRAM-SHA-256; wrong passwords are rejected          |
| Logging        | Logins, failed logins and permission errors are written to the log       |
| Monitoring     | Sizes, sessions, long transactions, dead tuples and cache hit ratio      |
| Verification   | Each step is checked with SQL, and the results are saved.                |

## 2. Architecture

```mermaid
flowchart LR
    A["pgAdmin 4 on Windows"] -->|"127.0.0.1:5433"| B["PostgreSQL 18 in Docker"]
    B --> C[("Docker volume: pgdata")]
```

- PostgreSQL runs in Docker Compose.
- The database port is published only on `127.0.0.1` and is not reachable from other machines.
- The administrator password is read from a local file that is not committed to GitHub.

## 3. Database Design

**Database:** `shopdb` · **Schema:** `app` (owned by `shop_owner`)

| Table             | Purpose     | Key rules                                                                                           |
| ----------------- | ----------- | --------------------------------------------------------------------------------------------------- |
| `app.customers`   | Customers   | Unique email address, required name                                                                 |
| `app.orders`      | Orders      | Must reference an existing customer; allowed status values; total amount cannot be negative         |
| `app.order_items` | Order lines | Must reference an existing order; quantity must be greater than zero; unit price cannot be negative |

### Entity-Relationship Diagram

```mermaid
erDiagram
    customers ||--o{ orders : "places"
    orders ||--o{ order_items : "contains"

    customers {
        bigint id PK "identity"
        text full_name "NOT NULL"
        text email UK "NOT NULL"
        text city
        timestamptz created_at "NOT NULL, default now()"
    }
    orders {
        bigint id PK "identity"
        bigint customer_id FK "NOT NULL"
        text status "pending, paid, shipped, cancelled"
        numeric total_amount "12,2; >= 0"
        timestamptz created_at "NOT NULL, default now()"
    }
    order_items {
        bigint id PK "identity"
        bigint order_id FK "NOT NULL"
        text product_name "NOT NULL"
        integer quantity "> 0"
        numeric unit_price "10,2; >= 0"
    }
```

- A customer can have zero or many orders. Every order belongs to exactly one customer (`customer_id` is `NOT NULL`).
- An order can have zero or many items. Every item belongs to exactly one order (`order_id` is `NOT NULL`).
- An order without items is allowed by the schema. The diagram shows the rules the database enforces, not business wishes.

### Roles

| Role          | Can log in | Purpose                                          |
| ------------- | ---------- | ------------------------------------------------ |
| `shop_owner`  | No         | Owns the schema and tables                       |
| `app_rw`      | No         | Group role for application read and write access |
| `app_ro`      | No         | Group role for read-only access                  |
| `app_user`    | Yes        | Application user, member of `app_rw`             |
| `report_user` | Yes        | Reporting user, member of `app_ro`               |

**Why `shop_owner` owns the tables:** In PostgreSQL, a table owner can drop or alter its tables. Separating ownership from the application user reduces the impact of an application error or a compromised account.

## 4. Implementation

| Step | File                                               | Description                                                    |
| ---- | -------------------------------------------------- | -------------------------------------------------------------- |
| 1    | [`compose.yaml`](compose.yaml)                     | PostgreSQL 18 container, persistent volume and local-only port |
| 2    | [`sql/01_roles.sql`](sql/01_roles.sql)             | Group roles, login users and memberships                       |
| 3    | [`sql/02_schema.sql`](sql/02_schema.sql)           | `app` schema and three tables owned by `shop_owner`            |
| 4    | [`sql/03_sample_data.sql`](sql/03_sample_data.sql) | Repeatable synthetic test data                                 |
| 5    | [`sql/04_privileges.sql`](sql/04_privileges.sql)   | Least-privilege grants and default privileges                  |
| 6    | [`sql/05_logging.sql`](sql/05_logging.sql)         | Connection logging and a detailed log line prefix              |
| 7    | [`sql/06_monitoring.sql`](sql/06_monitoring.sql)   | Read-only health checks: sizes, sessions, dead tuples, cache   |
| 8    | [`docs/RUNBOOK.md`](docs/RUNBOOK.md)               | Step-by-step procedures for nine common operational situations |

Passwords for login users are set in pgAdmin and are not stored in this repository.

## 5. Tests and Results

| Check                      | Expected result                                           | Result         | Evidence                                  |
| -------------------------- | --------------------------------------------------------- | -------------- | ----------------------------------------- |
| Roles and memberships      | No superuser; login users belong to the correct group     | Passed         | [Screenshot](evidence/01_roles.png)       |
| Schema and table ownership | Schema and tables owned by `shop_owner`                   | Passed         | [Screenshot](evidence/02_schema.png)      |
| Sample data                | 20 customers, 50 orders, 101 order items                  | Passed         | [Screenshot](evidence/03_sample_data.png) |
| Order totals               | Orders with a wrong total: 0                              | Passed         | [Screenshot](evidence/03_sample_data.png) |
| Access control tests       | Permitted operations allowed, forbidden operations denied | Passed (12/12) | [Test results](evidence/test_results.md)  |
| Authentication tests       | Correct password accepted, wrong password rejected        | Passed (2/2)   | [Test results](evidence/test_results.md)  |
| Logging tests              | Login, permission error and failed login are logged       | Passed (3/3)   | [Test results](evidence/test_results.md)  |
| Monitoring checks          | Six read-only health checks run and recorded              | Done           | [Operational checks](evidence/test_results.md#operational-checks) |
| **All tests**              |                                                           | **17/17**      | [Test results](evidence/test_results.md)  |

### Next steps

- [x] Grant least-privilege access and default privileges
- [x] Test permitted and denied operations for each user
- [x] Verify SCRAM-SHA-256 authentication and a failed login
- [x] Review connection and error logs
- [x] Add monitoring queries and a manual VACUUM check
- [x] Write an operations runbook
- [x] Add an entity-relationship diagram (ERD)

## 6. Limitations

- Single-server lab on a personal computer; no high availability or replication
- TLS is not configured.
- The default Docker image uses `trust` for local connections inside the container (pg_hba.conf lines 117–126). Anyone with access to the container could connect without a password. Connections from pgAdmin match line 128 and require SCRAM-SHA-256. In production, the `trust` rules would be removed.
- The data is synthetic and small.

## 7. How to Reproduce

**Requirements:** Docker Desktop and pgAdmin 4

1. Create `secrets/postgres_password.txt` and put a strong password on a single line.
2. Start the `db` service defined in `compose.yaml`.
3. In pgAdmin, connect to `127.0.0.1`, port `5433`, user `postgres`.
4. Run [`sql/01_roles.sql`](sql/01_roles.sql) in the `postgres` database.
5. Run `CREATE DATABASE shopdb;` on its own.
6. Connect to `shopdb`, then run [`sql/02_schema.sql`](sql/02_schema.sql) and [`sql/03_sample_data.sql`](sql/03_sample_data.sql).
7. In `shopdb`, run [`sql/04_privileges.sql`](sql/04_privileges.sql).
8. Set passwords for `app_user` and `report_user` in pgAdmin.
9. Run each statement in [`sql/05_logging.sql`](sql/05_logging.sql) on its own. `ALTER SYSTEM` cannot run inside a transaction block.
10. In `shopdb`, run each section of [`sql/06_monitoring.sql`](sql/06_monitoring.sql) on its own.

**Never commit the `secrets/` folder.**

## Tech Stack

PostgreSQL 18 · Docker Compose · pgAdmin 4 · SQL
