-- The product this item is, for the code and photo on the bill. Null for something not in the list of products.
alter table project_items add column product_id integer references products;
