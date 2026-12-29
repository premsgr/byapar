-- Customers and suppliers. One list, because the same person can be both.
create table parties (
  id integer generated always as identity primary key,
  name text not null,
  phone text not null default '',
  -- Balance from the notebook on day one. Positive: they owe the business. Negative: the business owes them.
  opening_balance numeric(12,2) not null default 0
);
-- Two rows for one person would split their balance.
create unique index on parties (lower(name));

create table entries (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  party_id integer not null references parties,
  kind text not null check (kind in ('sale', 'purchase', 'received', 'paid')),
  amount numeric(12,2) not null check (amount > 0),
  -- The part of a sale or purchase that was paid on the spot.
  settled numeric(12,2) not null default 0 check (settled between 0 and amount),
  -- What the entry adds to the party's balance.
  effect numeric(12,2) not null generated always as (
    case kind
      when 'sale' then amount - settled
      when 'purchase' then settled - amount
      when 'paid' then amount
      else -amount
    end
  ) stored,
  entry_date date not null,
  note text not null default '',
  photo_key text, -- the file is in MinIO
  voided_at timestamptz,
  created_at timestamptz not null default now(),
  check (settled = 0 or kind in ('sale', 'purchase'))
);
create index on entries (party_id, entry_date);
