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
