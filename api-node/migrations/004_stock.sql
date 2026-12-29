-- Furniture the workshop makes. How many there are is worked out from product_moves.
create table products (
  id integer generated always as identity primary key,
  name text not null
);
create unique index on products (lower(name));

create table product_moves (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  product_id integer not null references products,
  from_stage text check (from_stage in ('parts', 'joined', 'painted')), -- null: newly made, or found when counting
  to_stage text check (to_stage in ('parts', 'joined', 'painted', 'delivered')), -- null: missing when counting
  quantity integer not null check (quantity > 0), -- parts are counted as whole sets
  move_date date not null,
  note text not null default '',
  voided_at timestamptz,
  created_at timestamptz not null default now(),
  check (from_stage is distinct from to_stage)
);
create index on product_moves (product_id);

-- Wood, paint, hardware.
create table materials (
  id integer generated always as identity primary key,
  name text not null,
  unit text not null
);
create unique index on materials (lower(name));

create table material_moves (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  material_id integer not null references materials,
  kind text not null check (kind in ('in', 'used', 'found', 'lost')), -- found and lost correct the count
  quantity numeric(12,2) not null check (quantity > 0),
  price numeric(12,2) not null default 0 check (price >= 0), -- for one unit; 0 when not known
  project_id uuid references projects,
  -- What the move adds to the stock, and what it costs its project.
  change numeric(12,2) not null generated always as (
    case when kind in ('in', 'found') then quantity else -quantity end
  ) stored,
  cost numeric(16,2) not null generated always as (round(quantity * price, 2)) stored,
  move_date date not null,
  note text not null default '',
  voided_at timestamptz,
  created_at timestamptz not null default now(),
  check (project_id is null or kind = 'used')
);
create index on material_moves (material_id);
create index on material_moves (project_id);
