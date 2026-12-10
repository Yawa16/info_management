-- Migration 009 is already applied; refresh PostgREST's cache for its RPCs and views.
NOTIFY pgrst, 'reload schema';
