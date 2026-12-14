-- A) Morning of the demo: touch every row so source freshness passes, then
--    sync in Fivetran. (_fivetran_synced only advances for changed rows.)
update staging.campaigns set updated_at = current_timestamp;
update staging.customers set updated_at = current_timestamp;
update staging.subscriptions set updated_at = current_timestamp;
update staging.invoices set updated_at = current_timestamp;
update staging.payments set updated_at = current_timestamp;

-- B) Live soft-delete (run this statement on its own, then sync).
-- delete from staging.payments where payment_id = (select max(payment_id) from staging.payments);

-- C) Live schema evolution (run on its own, then sync).
-- alter table staging.customers add column industry varchar(100);
-- update staging.customers set industry = 'software', updated_at = current_timestamp
-- where customer_id <= 1010;
