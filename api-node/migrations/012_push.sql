-- The phone's Firebase installation id, for notifications. On the session, so they stop when the sign-in ends.
alter table sessions add column push_id text;
