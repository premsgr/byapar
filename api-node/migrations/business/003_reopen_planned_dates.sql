-- What a payment took off a planned date, to put it back when the payment is cancelled.
-- Null for other entries, and for payments recorded before this.
alter table entries
  add reminder_id uuid references reminders,
  add reminder_amount numeric(12,2),
  add check ((reminder_id is null) = (reminder_amount is null));
