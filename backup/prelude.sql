-- Prints 1-prelude.sql: what must exist before any table is created.
SELECT format('CREATE EXTENSION IF NOT EXISTS %I WITH SCHEMA %I;', extname, extnamespace::regnamespace::text)
FROM pg_extension WHERE extname <> 'plpgsql' ORDER BY extname;

-- pg_dump writes grants as if a new object starts closed. A new Supabase
-- project grants everything on new objects to its API roles, and nothing in the
-- dump takes that back. Switch it off first; the main file ends by restoring
-- the database's own default privileges.
SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON %s FROM anon, authenticated, service_role;', kind)
FROM unnest(ARRAY['TABLES', 'SEQUENCES', 'FUNCTIONS']) AS kind;
