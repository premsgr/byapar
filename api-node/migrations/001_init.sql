create table users (
  id integer generated always as identity primary key,
  phone text not null unique,
  pin_hash text not null,
  failed_attempts integer not null default 0,
  locked_until timestamptz
);

create table sessions (
  token_hash text primary key,
  user_id integer not null references users on delete cascade,
  expires_at timestamptz not null
);

create table employees (
  id integer generated always as identity primary key,
  name text not null,
  phone text not null default '',
  daily_rate numeric(10,2) not null check (daily_rate > 0),
  -- Balance from the notebook on day one. Positive: owed to the employee. Negative: old advance.
  opening_balance numeric(12,2) not null default 0,
  active boolean not null default true
);

create table attendance (
  employee_id integer not null references employees,
  work_date date not null,
  hours numeric(4,2) not null check (hours between 0 and 24),
  -- Copied from the employee so a later raise does not change old days.
  daily_rate numeric(10,2) not null,
  -- Rounded per day so that monthly totals always add up.
  earned numeric(12,2) not null generated always as (round(hours * daily_rate / 8, 2)) stored,
  primary key (employee_id, work_date)
);
create index on attendance (work_date);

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
