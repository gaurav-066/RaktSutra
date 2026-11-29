-- BloodBank query examples. Run after creating the schema in 01_schema.sql.
USE BloodBank;

-- 1. Available donors for a blood group, with optional location details.
SELECT donor_id, name, blood_group, phone, email, city, pincode,
       last_donation_date, date_of_birth
  FROM Donor
 WHERE available = TRUE
   AND blood_group = 'O+'
 ORDER BY city, name;

-- 2. Donors with no recorded donation date, ordered by blood group and location.
SELECT donor_id, name, blood_group, city, phone
  FROM Donor
 WHERE available = TRUE
   AND last_donation_date IS NULL
 ORDER BY blood_group, city, name;

-- 3. Requests with requester contact details.
SELECT br.request_id, br.blood_group, br.units_required, br.units_fulfilled,
       br.urgency, br.request_status, br.city, br.pincode, br.created_at,
       r.requester_id, r.name AS requester_name, r.phone AS requester_phone,
       r.city AS requester_city
  FROM Blood_Request AS br
  JOIN Requester AS r ON r.requester_id = br.requester_id
 ORDER BY br.created_at DESC, br.request_id DESC;

-- 4. Requests for a particular blood group and city.
SELECT br.request_id, br.blood_group, br.units_required, br.units_fulfilled,
       br.urgency, br.request_status, br.city, br.pincode, br.created_at,
       r.name AS requester_name, r.phone AS requester_phone
  FROM Blood_Request AS br
  JOIN Requester AS r ON r.requester_id = br.requester_id
 WHERE br.blood_group = 'A+'
   AND br.city = 'Jaipur'
 ORDER BY br.created_at DESC;

-- 5. Donor allocations and their notification/response state.
SELECT rd.allocation_id, br.request_id, br.blood_group AS requested_blood_group,
       br.units_required, br.units_fulfilled, br.request_status,
       d.donor_id, d.name AS donor_name, d.blood_group AS donor_blood_group,
       d.phone AS donor_phone, rd.notification_status, rd.response_status,
       rd.units_offered
  FROM Request_Donor AS rd
  JOIN Blood_Request AS br ON br.request_id = rd.request_id
  JOIN Donor AS d ON d.donor_id = rd.donor_id
 ORDER BY br.request_id, rd.allocation_id;

-- 6. Allocation/response counts by request and recorded status values.
SELECT br.request_id, br.blood_group, br.units_required, br.request_status,
       rd.notification_status, rd.response_status,
       COUNT(rd.allocation_id) AS allocation_count,
       COALESCE(SUM(rd.units_offered), 0) AS units_offered
  FROM Blood_Request AS br
  LEFT JOIN Request_Donor AS rd ON rd.request_id = br.request_id
 GROUP BY br.request_id, br.blood_group, br.units_required,
          br.request_status, rd.notification_status, rd.response_status
 ORDER BY br.request_id, rd.notification_status, rd.response_status;

-- 7. Fulfillment progress and remaining units for each request.
SELECT br.request_id, br.blood_group, br.units_required, br.units_fulfilled,
       GREATEST(br.units_required - COALESCE(br.units_fulfilled, 0), 0)
         AS units_remaining,
       ROUND(100.0 * COALESCE(br.units_fulfilled, 0)
             / NULLIF(br.units_required, 0), 1) AS fulfillment_percent,
       br.request_status, br.urgency, br.city, br.pincode, br.created_at
  FROM Blood_Request AS br
 ORDER BY units_remaining DESC, br.created_at DESC;

-- 8. Donation records linked to the donor, request, and requester.
SELECT dn.donation_id, dn.donation_date, dn.units_donated,
       dn.donation_status, rd.allocation_id, rd.response_status,
       d.donor_id, d.name AS donor_name, d.blood_group AS donor_blood_group,
       br.request_id, br.blood_group AS requested_blood_group,
       r.name AS requester_name, r.phone AS requester_phone
  FROM Donation AS dn
  JOIN Request_Donor AS rd ON rd.allocation_id = dn.allocation_id
  JOIN Donor AS d ON d.donor_id = rd.donor_id
  JOIN Blood_Request AS br ON br.request_id = rd.request_id
  JOIN Requester AS r ON r.requester_id = br.requester_id
 ORDER BY dn.donation_date DESC, dn.donation_id DESC;

-- 9. Donation totals by donor, including the recorded donation statuses.
SELECT d.donor_id, d.name AS donor_name, d.blood_group,
       dn.donation_status, COUNT(dn.donation_id) AS donation_count,
       COALESCE(SUM(dn.units_donated), 0) AS units_donated
  FROM Donor AS d
  LEFT JOIN Request_Donor AS rd ON rd.donor_id = d.donor_id
  LEFT JOIN Donation AS dn ON dn.allocation_id = rd.allocation_id
 GROUP BY d.donor_id, d.name, d.blood_group, dn.donation_status
 ORDER BY d.donor_id, dn.donation_status;

-- 10. Donation activity by date and recorded status.
SELECT dn.donation_date, dn.donation_status,
       COUNT(dn.donation_id) AS donation_count,
       COALESCE(SUM(dn.units_donated), 0) AS units_donated
  FROM Donation AS dn
 GROUP BY dn.donation_date, dn.donation_status
 ORDER BY dn.donation_date DESC, dn.donation_status;
