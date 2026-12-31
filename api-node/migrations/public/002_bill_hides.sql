-- The parts the owner does not want printed on bills, so that a part added later is printed until it is turned off.
alter table business add bill_hides text[] not null default '{}';
