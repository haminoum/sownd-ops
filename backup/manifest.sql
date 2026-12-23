-- Prints one line per object and per table's rows. Run it on the source, in the
-- dump's snapshot, and on a restored copy: the two outputs must be identical.
SET search_path = '';
SET timezone = 'UTC';
SET datestyle = 'ISO';
SET intervalstyle = 'postgres';
SET extra_float_digits = 1;

CREATE FUNCTION pg_temp.acl(a aclitem[]) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(g, ',' ORDER BY g), '') FROM (
    SELECT CASE x.grantee WHEN 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || ':' || x.privilege_type || CASE WHEN x.is_grantable THEN '*' ELSE '' END AS g
    FROM pg_catalog.aclexplode(a) x) s
$$;
CREATE TEMP VIEW ns AS SELECT oid FROM pg_catalog.pg_namespace WHERE nspname IN ('public', 'supabase_migrations');

SELECT 'schema', n.nspname, pg_temp.acl(n.nspacl) FROM pg_catalog.pg_namespace n WHERE n.oid IN (SELECT oid FROM ns) ORDER BY 2;
SELECT 'extension', extname, extnamespace::regnamespace FROM pg_catalog.pg_extension ORDER BY 2;
SELECT 'relation', oid::regclass, relkind, relowner::regrole, relrowsecurity, relforcerowsecurity, reloptions,
  pg_temp.acl(coalesce(relacl, pg_catalog.acldefault(CASE relkind WHEN 'S' THEN 'S' ELSE 'r' END::"char", relowner)))
FROM pg_catalog.pg_class WHERE relnamespace IN (SELECT oid FROM ns) AND relkind IN ('r', 'v', 'm', 'S', 'p', 'f') ORDER BY oid::regclass::text;
SELECT 'column', a.attrelid::regclass, a.attname, pg_catalog.format_type(a.atttypid, a.atttypmod), a.attnotnull, a.attgenerated, a.attidentity,
  md5(pg_catalog.pg_get_expr(d.adbin, d.adrelid)), pg_temp.acl(a.attacl)
FROM pg_catalog.pg_attribute a JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
LEFT JOIN pg_catalog.pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
WHERE c.relnamespace IN (SELECT oid FROM ns) AND c.relkind IN ('r', 'v', 'm', 'p', 'f') AND a.attnum > 0 AND NOT a.attisdropped
ORDER BY a.attrelid::regclass::text, a.attname;
SELECT 'constraint', conrelid::regclass, conname, convalidated, md5(pg_catalog.pg_get_constraintdef(oid))
FROM pg_catalog.pg_constraint WHERE connamespace IN (SELECT oid FROM ns) ORDER BY conrelid::regclass::text, conname;
SELECT 'index', indexrelid::regclass, indisvalid, md5(pg_catalog.pg_get_indexdef(indexrelid))
FROM pg_catalog.pg_index i JOIN pg_catalog.pg_class c ON c.oid = i.indexrelid WHERE c.relnamespace IN (SELECT oid FROM ns) ORDER BY indexrelid::regclass::text;
SELECT 'view', oid::regclass, md5(pg_catalog.pg_get_viewdef(oid))
FROM pg_catalog.pg_class WHERE relnamespace IN (SELECT oid FROM ns) AND relkind IN ('v', 'm') ORDER BY oid::regclass::text;
SELECT 'function', oid::regprocedure, proowner::regrole, md5(CASE WHEN prokind = 'a' THEN '' ELSE pg_catalog.pg_get_functiondef(oid) END),
  pg_temp.acl(coalesce(proacl, pg_catalog.acldefault('f', proowner)))
FROM pg_catalog.pg_proc WHERE pronamespace IN (SELECT oid FROM ns) ORDER BY oid::regprocedure::text;
SELECT 'type', t.oid::regtype, t.typtype, (SELECT string_agg(enumlabel, ',' ORDER BY enumsortorder) FROM pg_catalog.pg_enum e WHERE e.enumtypid = t.oid),
  pg_temp.acl(coalesce(t.typacl, pg_catalog.acldefault('T', t.typowner)))
FROM pg_catalog.pg_type t WHERE t.typnamespace IN (SELECT oid FROM ns) AND t.typtype IN ('e', 'd') ORDER BY t.oid::regtype::text;
SELECT 'policy', schemaname, tablename, policyname, permissive, roles, cmd, md5(qual), md5(with_check)
FROM pg_catalog.pg_policies WHERE schemaname IN ('public', 'auth', 'storage', 'realtime') ORDER BY 2, 3, 4;
SELECT CASE WHEN fn.nspname = 'supabase_functions' THEN 'webhook' ELSE 'trigger' END, t.tgrelid::regclass, t.tgname, t.tgenabled, md5(pg_catalog.pg_get_triggerdef(t.oid))
FROM pg_catalog.pg_trigger t JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid JOIN pg_catalog.pg_namespace fn ON fn.oid = p.pronamespace
WHERE NOT t.tgisinternal AND (c.relnamespace IN (SELECT oid FROM ns) OR p.pronamespace IN (SELECT oid FROM ns))
ORDER BY 1, t.tgrelid::regclass::text, t.tgname;
SELECT 'default-acl', defaclrole::regrole, defaclobjtype, pg_temp.acl(defaclacl)
FROM pg_catalog.pg_default_acl WHERE defaclnamespace IN (SELECT oid FROM ns) ORDER BY 2, 3;
SELECT 'publication', pubname, schemaname, tablename FROM pg_catalog.pg_publication_tables WHERE schemaname IN ('public') ORDER BY 2, 3, 4;
SELECT 'bucket', id, public, file_size_limit, allowed_mime_types FROM storage.buckets ORDER BY id;
SELECT 'cron', jobname, schedule, md5(command) FROM cron.job WHERE active ORDER BY jobname, schedule;
SELECT 'sequence', schemaname, sequencename, last_value FROM pg_catalog.pg_sequences WHERE schemaname IN ('public', 'supabase_migrations') ORDER BY 2, 3;
SELECT format('SELECT ''rows'', %L, count(*), coalesce(sum(hashtextextended(t::text, 0)::numeric), 0) FROM %s t;', oid::regclass, oid::regclass)
FROM pg_catalog.pg_class WHERE relnamespace IN (SELECT oid FROM ns) AND relkind = 'r' ORDER BY oid::regclass::text
\gexec
