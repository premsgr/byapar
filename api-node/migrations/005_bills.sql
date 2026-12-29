-- The seller's details, printed on every bill. Always one row.
create table business (
  id boolean primary key default true check (id),
  name text not null default '',
  address text not null default '',
  phone text not null default '',
  pan text not null default '',
  -- Only a business registered for VAT may charge it.
  vat_registered boolean not null default false
);
insert into business default values;

-- A bill never changes once made, so it keeps its own copy of everything printed on it.
create table bills (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  project_id uuid not null references projects,
  party_id integer not null references parties,
  -- The sale made with the bill, for what was not yet in the customer's balance.
  entry_id uuid references entries,
  fiscal_year text not null, -- Nepali, such as 2083/84
  number integer not null,
  bill_date date not null,
  bs_date text not null, -- the same day in the Nepali calendar
  seller jsonb not null,
  customer_name text not null,
  customer_address text not null,
  customer_pan text not null,
  items jsonb not null,
  subtotal numeric(14,2) not null,
  discount numeric(12,2) not null check (discount >= 0 and discount < subtotal),
  vat_rate numeric(4,2) not null, -- 0 when the business was not registered for VAT
  vat numeric(14,2) not null generated always as (round((subtotal - discount) * vat_rate / 100, 2)) stored,
  total numeric(14,2) not null generated always as (
    subtotal - discount + round((subtotal - discount) * vat_rate / 100, 2)
  ) stored,
  voided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (fiscal_year, number)
);
create unique index on bills (project_id) where voided_at is null;
create index on bills (party_id);
