-- Money someone said they will pay, or that the owner plans to pay, on a day. It never counts in a balance.
create table reminders (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  party_id integer not null references parties,
  kind text not null check (kind in ('receive', 'pay')),
  amount numeric(12,2) not null check (amount > 0), -- lowered when only a part is paid
  due_date date not null,
  note text not null default '',
  closed_at timestamptz, -- paid in full, or removed
  created_at timestamptz not null default now()
);
create index on reminders (due_date) where closed_at is null;
