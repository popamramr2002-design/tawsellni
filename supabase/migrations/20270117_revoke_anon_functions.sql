-- ═══════════════════════════════════════════════════════════════════════════
-- 20270117_revoke_anon_functions.sql — the public key reaches three functions
-- ═══════════════════════════════════════════════════════════════════════════
-- The 2026-12-23 review found 83 SECURITY DEFINER functions executable by
-- anon, three of them that way by Postgres default and the rest by explicit
-- grant. Anon is the key that ships inside the client bundle, so that was a
-- public API nobody designed. One of them, notify_user, let anyone write a
-- notification into any user's inbox; it was revoked in 20270112.
--
-- The signed-out app needs exactly three, taken from the client code rather
-- than from the function names:
--   get_public_settings   the settings repository, called before any session
--   create_guest_request  the guest ride flow
--   get_guest_request     polling that guest ride
-- Everything else loses anon.
--
-- Where a function carries no explicit grant list it is reachable through the
-- default PUBLIC grant, and revoking PUBLIC would also take it from
-- `authenticated` and `service_role`, which inherit it. Those statements
-- therefore grant to authenticated and service_role FIRST and only then revoke
-- public and anon: signed-in users and the edge functions keep exactly what
-- they had, and only anon loses.
--
-- Generated from the catalogue with oid::regprocedure, so every name and
-- argument list is the database's own spelling and not a transcription.
-- ═══════════════════════════════════════════════════════════════════════════

revoke execute on function accept_offer(uuid) from anon;
revoke execute on function accept_school_line(uuid) from anon;
revoke execute on function activate_role(user_role) from anon;
revoke execute on function admin_overview() from anon;
revoke execute on function app_settings_log_change() from anon;
revoke execute on function approve_topup(uuid,text) from anon;
revoke execute on function approve_withdrawal(uuid,text) from anon;
revoke execute on function attach_trip_proof(uuid,text) from anon;
revoke execute on function cancel_request(uuid,text) from anon;
revoke execute on function captain_accept_request(uuid,numeric) from anon;
revoke execute on function captain_has_offer(uuid) from anon;
revoke execute on function captain_level_discount(uuid) from anon;
revoke execute on function captain_offered_to_rider(uuid) from anon;
revoke execute on function captain_set_location(double precision,double precision,boolean) from anon;
revoke execute on function commission_rate_for(uuid) from anon;
revoke execute on function count_eligible_captains(double precision,double precision,boolean,integer) from anon;
revoke execute on function current_role_of(uuid) from anon;
revoke execute on function delivery_code_required(uuid) from anon;
revoke execute on function eligible_captains_for_ride(uuid,uuid) from anon;
revoke execute on function enforce_female_only_offer() from anon;
revoke execute on function female_only_effective_for_request(uuid) from anon;
revoke execute on function female_only_now() from anon;
revoke execute on function female_only_window_active(uuid) from anon;
revoke execute on function fill_comment_author() from anon;
revoke execute on function guard_gender_verification() from anon;
revoke execute on function has_role(user_role) from anon;
revoke execute on function i_am_female_verified() from anon;
revoke execute on function is_admin() from anon;
revoke execute on function is_admin_role() from anon;
revoke execute on function is_parent() from anon;
revoke execute on function is_trip_counterpart(uuid) from anon;
revoke execute on function log_audit() from anon;
revoke execute on function log_request_status_change() from anon;
revoke execute on function mint_delivery_code() from anon;
revoke execute on function monthly_report(uuid,timestamp with time zone) from anon;
revoke execute on function my_captain_verified() from anon;
revoke execute on function my_roles() from anon;
revoke execute on function nearby_captains(double precision,double precision,integer) from anon;
revoke execute on function negotiation_bounds(numeric) from anon;
revoke execute on function negotiation_enabled() from anon;
revoke execute on function negotiation_percent(text,numeric) from anon;
revoke execute on function news_feed(uuid) from anon;
revoke execute on function notify_otp_request_push() from anon;
revoke execute on function offers_price_within_bounds() from anon;
revoke execute on function pay_school_invoice(uuid,text) from anon;
revoke execute on function payment_method_enabled(text) from anon;
revoke execute on function place_market_order(text,double precision,double precision,numeric,jsonb,text) from anon;
revoke execute on function platform_report(timestamp with time zone,timestamp with time zone) from anon;
revoke execute on function rate_trip(uuid,integer,text) from anon;
revoke execute on function refresh_captain_level(uuid) from anon;
revoke execute on function refresh_docs_verified(uuid) from anon;
revoke execute on function reject_topup(uuid,text) from anon;
revoke execute on function reject_withdrawal(uuid,text) from anon;
revoke execute on function relax_female_only(uuid) from anon;
revoke execute on function request_fare(uuid,numeric,numeric,trip_mode,integer,text,numeric) from anon;
revoke execute on function requests_price_from_catalogue() from anon;
revoke execute on function review_document(uuid,doc_status,text) from anon;
revoke execute on function review_gender_verification(uuid,doc_status,text,text) from anon;
revoke execute on function rider_owns_request(uuid) from anon;
revoke execute on function role_docs_complete(uuid,user_role) from anon;
revoke execute on function set_active_vehicle(uuid) from anon;
revoke execute on function set_captain_active(boolean) from anon;
revoke execute on function set_school_service(boolean) from anon;
grant execute on function st_estimatedextent(text,text,text) to authenticated, service_role; revoke execute on function st_estimatedextent(text,text,text) from public, anon;
grant execute on function st_estimatedextent(text,text,text,boolean) to authenticated, service_role; revoke execute on function st_estimatedextent(text,text,text,boolean) from public, anon;
grant execute on function st_estimatedextent(text,text) to authenticated, service_role; revoke execute on function st_estimatedextent(text,text) from public, anon;
revoke execute on function submit_gender_verification(text,text,text,text) from anon;
revoke execute on function submit_kitchen_application(text,text,text,text,text[],text) from anon;
revoke execute on function suggest_price(uuid,numeric,numeric) from anon;
revoke execute on function sync_role_activation(uuid,user_role) from anon;
revoke execute on function sync_service_type_active() from anon;
revoke execute on function toggle_post_like(uuid) from anon;
revoke execute on function trg_offers_notify_rider() from anon;
revoke execute on function trg_requests_notify_cancel() from anon;
revoke execute on function trg_trips_notify_stage() from anon;
revoke execute on function validate_promo(text,numeric) from anon;
revoke execute on function verify_delivery_code(uuid,text) from anon;
revoke execute on function wallet_report(uuid,timestamp with time zone,timestamp with time zone) from anon;
