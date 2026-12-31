-- One business's own tables. They are created in its schema, so never name a schema here.
create table employees (
  id integer generated always as identity primary key,
  name text not null,
  phone text not null default '',
  daily_rate numeric(10,2) not null check (daily_rate > 0),
  -- Balance from the notebook on day one. Positive: owed to the employee. Negative: old advance.
  opening_balance numeric(12,2) not null default 0,
  active boolean not null default true,
  photo_key text -- the file is in MinIO
);

create table employee_payments (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  employee_id integer not null references employees,
  kind text not null check (kind in ('advance', 'expense', 'salary')),
  amount numeric(12,2) not null check (amount > 0),
  paid_on date not null,
  -- The date it counts against: salary paid late still belongs to the month it was for.
  applies_on date not null,
  note text not null default '',
  voided_at timestamptz
);
create index on employee_payments (employee_id, applies_on);

-- An advance an employee asked for. It counts in the salary only through the payment made when it is given.
create table advance_requests (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  employee_id integer not null references employees,
  amount numeric(12,2) not null check (amount > 0),
  note text not null default '',
  created_at timestamptz not null default now(),
  answer text check (answer in ('given', 'declined', 'withdrawn')), -- null while waiting
  payment_id uuid unique references employee_payments,
  check ((answer is not distinct from 'given') = (payment_id is not null))
);
-- One waiting request each.
create unique index on advance_requests (employee_id) where answer is null;
create index on advance_requests (employee_id, created_at);

-- Customers and suppliers. One list, because the same person can be both.
create table parties (
  id integer generated always as identity primary key,
  name text not null,
  phone text not null default '',
  -- Balance from the notebook on day one. Positive: they owe the business. Negative: the business owes them.
  opening_balance numeric(12,2) not null default 0,
  pan text not null default '' check (pan ~ '^([0-9]{9})?$')
);
-- Two rows for one person would split their balance.
create unique index on parties (lower(name));

create table projects (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  party_id integer not null references parties, -- the customer
  name text not null,
  note text not null default '',
  -- Finished projects are no longer offered when marking attendance or purchases.
  done boolean not null default false,
  created_at timestamptz not null default now()
);

create table attendance (
  employee_id integer not null references employees,
  work_date date not null,
  hours numeric(4,2) not null check (hours between 0 and 24),
  -- Copied from the employee so a later raise does not change old days.
  daily_rate numeric(10,2) not null,
  -- Rounded per day so that monthly totals always add up.
  earned numeric(12,2) not null generated always as (round(hours * daily_rate / 8, 2)) stored,
  -- shortcut: one project per person per day; split the hours into their own table if half days on two projects matter.
  project_id uuid references projects,
  primary key (employee_id, work_date)
);
create index on attendance (work_date);
create index on attendance (project_id);

create table entries (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  party_id integer not null references parties,
  kind text not null check (kind in ('sale', 'purchase', 'received', 'paid', 'discount')),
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
  project_id uuid references projects,
  -- The number on the supplier's own bill. Bills to customers are numbered in the bills table.
  bill_number text not null default '',
  check (settled = 0 or kind in ('sale', 'purchase')),
  check (bill_number = '' or kind = 'purchase'),
  -- Money received can belong to a project, and a discount given after the work always does.
  check (case kind when 'paid' then project_id is null when 'discount' then project_id is not null else true end)
);
create index on entries (party_id, entry_date);
create index on entries (project_id);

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

-- Furniture the workshop makes. How many there are is worked out from product_moves.
-- Many designs can share a name such as Sofa. The code and the photo tell them apart.
create table products (
  id integer generated always as identity primary key,
  name text not null,
  -- Made from the kind, size and colour, then a design number, such as SO3W24. Null until one is given.
  code text unique,
  price numeric(12,2) not null default 0 check (price >= 0), -- for one piece; 0 when not set
  photo_key text, -- the file is in MinIO
  size text not null default '', -- as the owner says it, such as 7x4
  request_id uuid unique -- made by the app, so a retried request does not add the product twice
);

-- What the owner can choose from when making a product code. The letters go into the code.
create table product_options (
  id integer generated always as identity primary key,
  type text not null check (type in ('kind', 'colour')),
  name text not null,
  letters text not null,
  unique (type, letters),
  check (letters ~ case type when 'kind' then '^[A-Z]{2,3}$' else '^[A-Z]{1,2}$' end)
);
create unique index on product_options (type, lower(name));
insert into product_options (type, name, letters) values
  ('kind', 'टेबल (Table)', 'TA'), ('kind', 'कुर्सी (Chair)', 'CH'), ('kind', 'सोफा (Sofa)', 'SO'),
  ('kind', 'खाट (Bed)', 'BE'), ('kind', 'दराज (Cupboard)', 'CU'),
  ('colour', 'काठको रङ (Wood)', 'W'), ('colour', 'कालो (Black)', 'B'),
  ('colour', 'खैरो (Brown)', 'BR'), ('colour', 'सेतो (White)', 'WH');

create table project_items (
  project_id uuid not null references projects,
  position integer not null,
  name text not null,
  quantity numeric(10,2) not null check (quantity > 0),
  price numeric(12,2) not null check (price >= 0), -- for one piece; 0 until it is agreed
  amount numeric(14,2) not null generated always as (round(quantity * price, 2)) stored,
  -- The product this item is, for the code and photo on the bill. Null for something not in the list of products.
  product_id integer references products,
  -- What to make: the size as the customer says it, and any special requirements.
  size text not null default '',
  note text not null default '',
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

-- A bill never changes once made, so it keeps its own copy of everything printed on it.
create table bills (
  id uuid primary key, -- made by the app, so a retried request is not recorded twice
  project_id uuid references projects, -- null for a bill made straight from products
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
  bill_id uuid references bills, -- the bill that took the pieces out of stock
  check (from_stage is distinct from to_stage)
);
create index on product_moves (product_id);
create index on product_moves (bill_id);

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
