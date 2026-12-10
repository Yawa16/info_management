-- Migration 010 is already applied; refresh PostgREST's cache for the lookup tables.
NOTIFY pgrst, 'reload schema';
