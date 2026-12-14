-- A) Morning of the demo: touch every row so source freshness passes, then
--    sync in Fivetran. (_fivetran_synced only advances for changed rows.)
update marketing.campaigns set updated_at = current_timestamp;
update marketing.customers set updated_at = current_timestamp;
update finance.subscriptions set updated_at = current_timestamp;
update finance.invoices set updated_at = current_timestamp;
update finance.payments set updated_at = current_timestamp;

-- B) Live soft-delete (run this statement on its own, then sync).
-- delete from finance.payments where payment_id = (select max(payment_id) from finance.payments);

-- C) Live schema evolution (run on its own, then sync).
-- alter table marketing.customers add column industry varchar(100);
-- update marketing.customers set industry = 'software', updated_at = current_timestamp
-- where customer_id <= 1010;
