"""Turns pg_dump's output into a file that restores on Supabase without errors.

Usage: split.py MAIN WEBHOOKS < dump. Drops the statements only Supabase's own
superuser may run, and moves the Database Webhook triggers to their own file, so
that a restored copy does not call out before someone decides it should.
"""
import sys

DROP = ("CREATE SCHEMA public;", "ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin ")
in_copy = False
# Python would otherwise rewrite carriage returns inside functions and checks.
sys.stdin.reconfigure(encoding="utf-8", newline="\n")
with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as main, open(sys.argv[2], "w", encoding="utf-8", newline="\n") as webhooks:
    for line in sys.stdin:
        if in_copy:
            in_copy = line != "\\.\n"
        elif line.startswith("COPY ") and line.endswith(" FROM stdin;\n"):
            in_copy = True
        elif line.startswith(DROP):
            continue
        elif line.startswith("CREATE TRIGGER ") and " EXECUTE FUNCTION supabase_functions.http_request(" in line:
            if not line.endswith(";\n"):
                sys.exit("a webhook trigger spans several lines")
            webhooks.write(line)
            continue
        main.write(line)
