-- =====================================================================
--  RAKTSUTRA (BLOOD NETWORK) - File 3 of 3: demo queries
--  Run AFTER 01_schema.sql and 02_seed.sql, one block at a time.
--  Sections:  A. compatibility     B. analytics queries
--             C. rules in action   D. EXPLAIN demo
-- =====================================================================
USE blood_network;

-- =====================================================================
--  A. COMPATIBILITY LOOKUP
-- =====================================================================

-- A1. Who can give blood to a patient with a given group? (join on the lookup table)
SELECT c.donor_group AS can_donate_to_AplusPatient
  FROM Compatibility c WHERE c.recipient_group = 'A+' ORDER BY c.donor_group;

-- =====================================================================
--  B. ANALYTICS QUERIES
-- =====================================================================

-- B1. Open emergency requests
SELECT * FROM v_open_requests;

-- B2. Request funnel: how many donors were asked / accepted / declined / silent
SELECT r.request_id, r.patient_blood_grp, r.units_needed, r.status AS request_status,
       COUNT(rc.contact_id)                               AS asked,
       SUM(rc.status = 'Accepted')                        AS accepted,
       SUM(rc.status = 'Declined')                        AS declined,
       SUM(rc.status IN ('Sent','No Response'))           AS no_answer
  FROM Blood_Request r LEFT JOIN Request_Contact rc ON rc.request_id = r.request_id
 GROUP BY r.request_id, r.patient_blood_grp, r.units_needed, r.status
 ORDER BY r.request_id;

-- B3. Privacy check: phone numbers appear ONLY for donors who accepted
SELECT * FROM v_accepted_contacts;

-- B4. Donors in the system but unreachable (phone never verified) - they are skipped by every search
SELECT donor_id, name, blood_group, phone_verified FROM Donor WHERE phone_verified = FALSE;

-- B5. Audit trail: every approval / request status change, recorded by triggers
SELECT * FROM Audit_Log ORDER BY audit_id;

-- B6. Organisations still awaiting approval (approval workflow)
SELECT org_id, name, status FROM Organization WHERE status <> 'Approved';

-- =====================================================================
--  C. RULES IN ACTION (these statements are EXPECTED to fail where noted)
-- =====================================================================

-- C1. Under-age donor is rejected by trigger  ->  ERROR: Donor age must be between 18 and 65
INSERT INTO Donor (name, dob, gender, blood_group, phone, district_id, latitude, longitude)
VALUES ('Too Young', CURDATE() - INTERVAL 16 YEAR, 'Male', 'O+', '9222222201', 1, 26.9, 75.8);

-- C2. Bad phone number is rejected by CHECK  ->  ERROR: constraint failed
INSERT INTO Donor (name, dob, gender, blood_group, phone, district_id, latitude, longitude)
VALUES ('Bad Phone', CURDATE() - INTERVAL 30 YEAR, 'Male', 'O+', '12345', 1, 26.9, 75.8);

-- C3. Mock OTP flow, then create a request
CALL sp_send_otp('9333333301', 'Blood Request', @code);
SELECT @code AS otp_you_would_receive_by_sms;
-- creating a request BEFORE verifying fails  ->  ERROR: Verify your mobile number with OTP first
CALL sp_create_request('Test Requester', '9333333301', 'O+', 2, 9, 'Urgent', 24, @rid);
CALL sp_verify_otp('9333333301', 'Blood Request', @code);
CALL sp_create_request('Test Requester', '9333333301', 'O+', 2, 9, 'Urgent', 24, @rid);
SELECT @rid AS new_request_id;

-- C4. Notify donors, widening the radius until at least 4 have been asked
CALL sp_expand_search(@rid, 4);
SELECT rc.contact_id, d.blood_group, rc.radius_km, rc.status
  FROM Request_Contact rc JOIN Donor d ON d.donor_id = rc.donor_id
 WHERE rc.request_id = @rid ORDER BY rc.contact_id;

-- C5. Two donors accept; 2 units were needed, so the request flips to 'Matched'
SELECT MIN(contact_id) INTO @c1 FROM Request_Contact WHERE request_id = @rid;
SELECT MIN(contact_id) INTO @c2 FROM Request_Contact WHERE request_id = @rid AND contact_id > @c1;
CALL sp_respond_to_request(@c1, 'Accepted');
SELECT status FROM Blood_Request WHERE request_id = @rid;        -- still Open
CALL sp_respond_to_request(@c2, 'Accepted');
SELECT status FROM Blood_Request WHERE request_id = @rid;        -- now Matched
SELECT * FROM v_accepted_contacts WHERE request_id = @rid;       -- phones revealed only now
-- answering again fails  ->  ERROR: Contact not found or already answered
CALL sp_respond_to_request(@c1, 'Declined');

-- =====================================================================
--  D. INDEXES: before / after with EXPLAIN
-- =====================================================================
EXPLAIN SELECT donor_id FROM Donor
 WHERE status = 'Active' AND blood_group = 'O+' AND (next_eligible_date IS NULL OR next_eligible_date <= CURDATE());

ALTER TABLE Donor DROP INDEX idx_donor_search;
EXPLAIN SELECT donor_id FROM Donor
 WHERE status = 'Active' AND blood_group = 'O+' AND (next_eligible_date IS NULL OR next_eligible_date <= CURDATE());
CREATE INDEX idx_donor_search ON Donor (status, blood_group, next_eligible_date);
