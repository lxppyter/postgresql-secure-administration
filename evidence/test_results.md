# Access Control Test Results

**Environment:** PostgreSQL 18.7 in Docker, tested from pgAdmin 4
**Test date:** 2026-12-02
**Method:** Each test was run with a real login user, not as a superuser.
Expected results were written before the tests were run.
Every test that could change data was run in a transaction and rolled back.

## Summary

| Total | Passed | Failed |
| ----- | ------ | ------ |
| 14    | 14     | 0      |

## Results

| ID  | User        | Test                                                 | Expected                                                   | Actual                                                | Status |
| --- | ----------- | ---------------------------------------------------- | ---------------------------------------------------------- | ----------------------------------------------------- | ------ |
| T01 | report_user | SELECT from app.orders                               | Allowed, 50 rows counted                                   | Allowed, 50 rows counted                              | PASS   |
| T02 | report_user | DELETE from app.orders                               | Denied: permission denied for table orders                 | Denied: permission denied for table orders            | PASS   |
| T03 | report_user | INSERT into app.customers                            | Denied: permission denied for table customers              | Denied: permission denied for table customers         | PASS   |
| T04 | app_user    | INSERT into app.customers                            | Allowed                                                    | Allowed, inserted row returned; rolled back           | PASS   |
| T05 | app_user    | UPDATE order status to 'cancelled'                   | Allowed                                                    | Allowed, status returned as cancelled; rolled back    | PASS   |
| T06 | app_user    | DELETE from app.orders                               | Denied: permission denied for table orders                 | Denied: permission denied for table orders            | PASS   |
| T07 | app_user    | DROP TABLE app.order_items                           | Denied: must be owner of table order_items                 | Denied: must be owner of table order_items            | PASS   |
| T08 | app_user    | TRUNCATE app.order_items                             | Denied: permission denied for table order_items            | Denied: permission denied for table order_items       | PASS   |
| T09 | app_user    | CREATE TABLE in schema app                           | Denied: permission denied for schema app                   | Denied: permission denied for schema app              | PASS   |
| T10 | report_user | SELECT from a new table created by shop_owner        | Allowed by default privileges                              | Allowed, count = 0                                    | PASS   |
| T11 | report_user | INSERT into the same new table                       | Denied: permission denied for table privilege_test         | Denied: permission denied for table privilege_test    | PASS   |
| T12 | app_user    | UPDATE order status to an invalid value ('canceled') | Denied: violates check constraint orders_status_check      | Denied: violates check constraint orders_status_check | PASS   |
| T13 | app_user    | Connect from pgAdmin with the correct password       | Allowed; system_user = scram-sha-256:app_user              | Allowed                                               | PASS   |
| T14 | app_user    | Connect from pgAdmin with a wrong password           | Denied: password authentication failed for user "app_user" | Denied                                                | PASS   |

## Notes

- **T05:** The first run used the misspelled value `canceled`. The CHECK constraint rejected it, and no data was changed. The test was rerun with the correct value. The first result is recorded as T12.
- **T07:** `DROP TABLE` requires table ownership. It cannot be granted to another role with `GRANT`.
- **T10–T11:** The temporary table `app.privilege_test` was created as `shop_owner` and dropped after the tests.
- **Data check:** After the rolled-back tests, the customer count remained 20.

## Evidence

Screenshots are stored as `06_T01.png` to `06_T12.png` in this folder.
