# Access Control Test Results

Environment: PostgreSQL 18 in Docker, tested from pgAdmin 4 with real login users.
Every test that could change data was run in a transaction and rolled back.

| ID  | User        | Test                                          | Expected                                           | Actual | Status |
| --- | ----------- | --------------------------------------------- | -------------------------------------------------- | ------ | ------ |
| T01 | report_user | SELECT from app.orders                        | Allowed, 50 rows counted                           |        |        |
| T02 | report_user | DELETE from app.orders                        | Denied: permission denied for table orders         |        |        |
| T03 | report_user | INSERT into app.customers                     | Denied: permission denied for table customers      |        |        |
| T04 | app_user    | INSERT into app.customers                     | Allowed                                            |        |        |
| T05 | app_user    | UPDATE order status                           | Allowed                                            |        |        |
| T06 | app_user    | DELETE from app.orders                        | Denied: permission denied for table orders         |        |        |
| T07 | app_user    | DROP TABLE app.order_items                    | Denied: must be owner of table order_items         |        |        |
| T08 | app_user    | TRUNCATE app.order_items                      | Denied: permission denied for table order_items    |        |        |
| T09 | app_user    | CREATE TABLE in schema app                    | Denied: permission denied for schema app           |        |        |
| T10 | report_user | SELECT from a new table created by shop_owner | Allowed by default privileges                      |        |        |
| T11 | report_user | INSERT into the same new table                | Denied: permission denied for table privilege_test |        |        |
