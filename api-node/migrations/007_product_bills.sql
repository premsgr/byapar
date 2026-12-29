-- The code is made from the kind, size and colour, then a count, such as SO3W24. Null until one is given.
alter table products add column code text unique,
  add column price numeric(12,2) not null default 0 check (price >= 0); -- for one piece; 0 when not set

-- Null for a bill made straight from products.
alter table bills alter column project_id drop not null;

-- The bill that took the pieces out of stock.
alter table product_moves add column bill_id uuid references bills;
create index on product_moves (bill_id);
