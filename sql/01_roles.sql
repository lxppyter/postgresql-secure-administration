-- =====================================================================
-- 01_roles.sql
-- Purpose: Create group roles and login users, then add users to groups.
-- Run in:  postgres database, as the postgres user.
-- Turkish version with learning notes: sql/tr/01_roles.sql
-- =====================================================================

-- Roles that cannot log in (owner and group roles)
CREATE ROLE shop_owner NOLOGIN;
CREATE ROLE app_rw NOLOGIN;
CREATE ROLE app_ro NOLOGIN;

-- Roles that can log in
-- Passwords are set in pgAdmin, never in this file.
CREATE ROLE app_user LOGIN;
CREATE ROLE report_user LOGIN;

-- Add the users to their groups
GRANT app_rw TO app_user;
GRANT app_ro TO report_user;
