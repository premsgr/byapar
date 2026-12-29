-- The employee this login belongs to, who sees only what is under /me. Null for the owner, who sees everything.
alter table users add column employee_id integer unique references employees;
