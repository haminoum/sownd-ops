-- Prints 3-platform.sql: our own objects inside schemas Supabase manages,
-- which the main dump leaves out. Runs after the main file.
SELECT format('INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES (%L, %L, %L, %L, %L) ON CONFLICT (id) DO NOTHING;',
  id, name, public, file_size_limit, allowed_mime_types)
FROM storage.buckets ORDER BY id;

SELECT format('CREATE POLICY %I ON %I.%I AS %s FOR %s TO %s%s%s;', policyname, schemaname, tablename, permissive, cmd,
  (SELECT string_agg(CASE r WHEN 'public' THEN 'PUBLIC' ELSE quote_ident(r) END, ', ') FROM unnest(roles) AS r),
  ' USING (' || qual || ')', ' WITH CHECK (' || with_check || ')')
FROM pg_policies WHERE schemaname IN ('auth', 'storage', 'realtime') ORDER BY schemaname, tablename, policyname;

SELECT pg_get_triggerdef(t.oid) || ';'
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_proc p ON p.oid = t.tgfoid
WHERE NOT t.tgisinternal
  AND c.relnamespace::regnamespace::text IN ('auth', 'storage', 'realtime')
  AND p.pronamespace = 'public'::regnamespace
ORDER BY t.tgname;
