-- The owner's name. An employee's is on the employee.
alter table users add column name text not null default '';

alter table employees add column photo_key text; -- the file is in MinIO
alter table business add column photo_key text; -- the logo

-- What to make: the size as the customer says it, and any special requirements.
alter table project_items add column size text not null default '',
  add column note text not null default '';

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

-- The language of the phone, for its notifications.
alter table sessions add column english boolean not null default false;
