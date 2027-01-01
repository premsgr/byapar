-- Made by the app, so a retried request does not add the employee twice. Null for those added before this.
alter table employees add request_id uuid unique;

-- Money taken for expenses is an advance.
update employee_payments set kind = 'advance' where kind = 'expense';
alter table employee_payments drop constraint employee_payments_kind_check;
alter table employee_payments add check (kind in ('advance', 'salary'));

alter table products alter code set not null;

-- Bills from before the owner could choose what they print.
update bills set seller = seller || '{"hides": []}' where not seller ? 'hides';
