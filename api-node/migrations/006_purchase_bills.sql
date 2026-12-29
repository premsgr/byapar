alter table parties add column pan text not null default '' check (pan ~ '^([0-9]{9})?$');

-- The number on the supplier's own bill. Bills to customers are numbered in the bills table.
alter table entries add column bill_number text not null default '',
  add check (bill_number = '' or kind = 'purchase');
