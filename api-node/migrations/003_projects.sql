create table projects (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  party_id integer not null references parties, -- the customer
  name text not null,
  note text not null default '',
  -- Finished projects are no longer offered when marking attendance or purchases.
  done boolean not null default false,
  created_at timestamptz not null default now()
);

create table project_items (
  project_id uuid not null references projects,
  position integer not null,
  name text not null,
  quantity numeric(10,2) not null check (quantity > 0),
  price numeric(12,2) not null check (price >= 0), -- for one piece; 0 until it is agreed
  amount numeric(14,2) not null generated always as (round(quantity * price, 2)) stored,
  primary key (project_id, position)
);

-- Costs that are neither attendance nor a purchase from a supplier, such as transport.
create table project_costs (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  project_id uuid not null references projects,
  kind text not null check (kind in ('labour', 'material', 'other')),
  amount numeric(12,2) not null check (amount > 0),
  cost_date date not null,
  note text not null default '',
  voided_at timestamptz,
  created_at timestamptz not null default now()
);
create index on project_costs (project_id);

-- shortcut: one project per person per day; split the hours into their own table if half days on two projects matter.
alter table attendance add column project_id uuid references projects;
create index on attendance (project_id);

alter table entries add column project_id uuid references projects,
  add check (project_id is null or kind in ('sale', 'purchase'));
create index on entries (project_id);
