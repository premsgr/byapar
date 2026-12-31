-- What all businesses share. Each business keeps the rest in its own schema: see migrations/business.
create table users (
  id integer generated always as identity primary key,
  phone text not null unique,
  pin_hash text not null,
  failed_attempts integer not null default 0,
  locked_until timestamptz,
  name text not null default '', -- the owner's name; an employee's is on the employee
  photo_key text, -- the owner's photo, in MinIO; employees have theirs in employees
  is_admin boolean not null default false, -- may create businesses
  -- The employee this login belongs to, who sees only what is under /me. Both are null for an owner or admin.
  -- employees is in the business's own schema, so there is no foreign key.
  business_id integer,
  employee_id integer,
  unique (business_id, employee_id),
  check ((business_id is null) = (employee_id is null)),
  check (not is_admin or employee_id is null)
);

-- The name, address, phone and PAN are printed on every bill.
create table business (
  id integer generated always as identity primary key, -- its schema is business_<id>
  owner_id integer not null references users,
  name text not null,
  address text not null default '',
  phone text not null default '',
  pan text not null default '',
  -- Only a business registered for VAT may charge it.
  vat_registered boolean not null default false,
  photo_key text, -- the logo
  request_id uuid not null unique, -- made by the admin page, so a retried request does not create it twice
  created_at timestamptz not null default now()
);
create index on business (owner_id);
alter table users add foreign key (business_id) references business;

create table sessions (
  token_hash text primary key,
  user_id integer not null references users on delete cascade,
  expires_at timestamptz not null,
  -- The phone's Firebase installation id, for notifications. On the session, so they stop when the sign-in ends.
  push_id text,
  english boolean not null default false, -- the language of the phone, for its notifications
  is_admin boolean not null default false -- opens only the admin page, and other sessions never do
);
