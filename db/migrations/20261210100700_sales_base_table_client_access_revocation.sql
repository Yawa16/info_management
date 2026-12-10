-- Keep Sales data accessible only through authorized server-side actions.
-- The application uses the service-role client after checking the signed-in actor's rights.
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salesdetail ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment ENABLE ROW LEVEL SECURITY;

REVOKE ALL PRIVILEGES
  ON TABLE public.sales, public.salesdetail, public.payment
  FROM PUBLIC, anon, authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE
  ON TABLE public.sales, public.salesdetail, public.payment
  TO service_role;

NOTIFY pgrst, 'reload schema';
