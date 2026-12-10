-- Ensure every Price action has an exact, grantable Product right.
INSERT INTO public.rights (
  code,
  module_id,
  action,
  label,
  sort_order,
  stamp
)
SELECT catalogue.code,
       module.id,
       catalogue.action,
       catalogue.label,
       catalogue.sort_order,
       'CREATED system 2026-11-29 4:00 PM'
FROM (
  VALUES
    ('PRODUCT_PRICE_ADD', 'ADD', 'Add Price', 4),
    ('PRODUCT_PRICE_EDIT', 'EDIT', 'Edit Price', 5),
    ('PRODUCT_PRICE_DELETE', 'DELETE', 'Delete Price', 6)
) AS catalogue (code, action, label, sort_order)
JOIN public.module AS module
  ON module.code = 'PRODUCT'
ON CONFLICT (code) DO UPDATE
SET module_id = EXCLUDED.module_id,
    action = EXCLUDED.action,
    label = EXCLUDED.label,
    sort_order = EXCLUDED.sort_order,
    status = 'Active';

NOTIFY pgrst, 'reload schema';
