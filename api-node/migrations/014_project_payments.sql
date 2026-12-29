-- Money received can belong to a project, and a discount given after the work always does.
-- The generated effect column already takes a discount off the customer's balance.
alter table entries
  drop constraint entries_kind_check,
  drop constraint entries_check2,
  add constraint entries_kind_check check (kind in ('sale', 'purchase', 'received', 'paid', 'discount')),
  add constraint entries_project_check check (
    case kind when 'paid' then project_id is null when 'discount' then project_id is not null else true end
  );
