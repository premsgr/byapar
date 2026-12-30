-- Many designs can share a name such as Sofa. The code and the photo tell them apart.
drop index products_lower_idx;
alter table products add column size text not null default '', -- as the owner says it, such as 7x4
  add column request_id uuid unique; -- made by the app, so a retried request does not add the product twice
