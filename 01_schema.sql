-- =====================================================================
--  RAKTSUTRA (BLOOD NETWORK) - DBMS project
--  File 1 of 3: schema, constraints, indexes, function, triggers,
--               stored procedures, views, scheduled event.
--
--  Run order:  01_schema.sql  ->  02_seed.sql  ->  03_queries.sql
--  Target:     MySQL 8.0.16+ (CHECK constraints are enforced from 8.0.16).
--              Also tested on MariaDB 10.11.
--  CLI tip:    mysql -u root -p < 01_schema.sql
--
--  WARNING: the next line drops the database so the script can be re-run.
-- =====================================================================
DROP DATABASE IF EXISTS blood_network;
CREATE DATABASE blood_network CHARACTER SET utf8mb4;
USE blood_network;

-- ---------------------------------------------------------------------
--  1. REFERENCE / LOOKUP TABLES
-- ---------------------------------------------------------------------
CREATE TABLE State (
    state_id   INT PRIMARY KEY AUTO_INCREMENT,
    name       VARCHAR(60) NOT NULL UNIQUE
);

CREATE TABLE District (
    district_id INT PRIMARY KEY AUTO_INCREMENT,
    state_id    INT NOT NULL,
    name        VARCHAR(60) NOT NULL,
    latitude    DECIMAL(9,6) NOT NULL,   -- district centre: used when a user denies GPS
    longitude   DECIMAL(9,6) NOT NULL,
    UNIQUE (state_id, name),
    FOREIGN KEY (state_id) REFERENCES State(state_id),
    CHECK (latitude  BETWEEN -90  AND 90),
    CHECK (longitude BETWEEN -180 AND 180)
);

CREATE TABLE Blood_Group (
    group_code VARCHAR(3) PRIMARY KEY,   -- 'A+', 'O-', ...
    abo        VARCHAR(2) NOT NULL,
    rh         CHAR(1)    NOT NULL,
    CHECK (group_code IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
    CHECK (rh IN ('+','-'))
);

-- Which donor group can give red cells to which recipient group.
CREATE TABLE Compatibility (
    donor_group     VARCHAR(3) NOT NULL,
    recipient_group VARCHAR(3) NOT NULL,
    PRIMARY KEY (donor_group, recipient_group),
    FOREIGN KEY (donor_group)     REFERENCES Blood_Group(group_code),
    FOREIGN KEY (recipient_group) REFERENCES Blood_Group(group_code)
);

-- Minimum gap between two donations, by gender.
CREATE TABLE Cooldown_Rule (
    gender        VARCHAR(10) PRIMARY KEY,
    min_gap_days  INT NOT NULL,
    CHECK (gender IN ('Male','Female','Other')),
    CHECK (min_gap_days > 0)
);

-- ---------------------------------------------------------------------
--  2. CORE ENTITIES
-- ---------------------------------------------------------------------
CREATE TABLE Organization (
    org_id        INT PRIMARY KEY AUTO_INCREMENT,
    name          VARCHAR(120) NOT NULL,
    org_type      VARCHAR(12)  NOT NULL,              -- Blood Bank | Hospital
    ownership     VARCHAR(12)  NOT NULL,              -- Govt | Charitable | Private
    district_id   INT NOT NULL,
    address       VARCHAR(255),
    phone         VARCHAR(15),
    email         VARCHAR(120),
    latitude      DECIMAL(9,6) NOT NULL,
    longitude     DECIMAL(9,6) NOT NULL,
    status        VARCHAR(10)  NOT NULL DEFAULT 'Pending',   -- admin approval workflow
    registered_on DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (name, district_id),
    FOREIGN KEY (district_id) REFERENCES District(district_id),
    CHECK (org_type  IN ('Blood Bank','Hospital')),
    CHECK (ownership IN ('Govt','Charitable','Private')),
    CHECK (status    IN ('Pending','Approved','Rejected')),
    CHECK (latitude  BETWEEN -90  AND 90),
    CHECK (longitude BETWEEN -180 AND 180)
);

CREATE TABLE Donor (
    donor_id           INT PRIMARY KEY AUTO_INCREMENT,
    name               VARCHAR(100) NOT NULL,
    dob                DATE         NOT NULL,           -- age is derived, never stored
    gender             VARCHAR(10)  NOT NULL,
    blood_group        VARCHAR(3)   NOT NULL,
    phone              VARCHAR(10)  NOT NULL UNIQUE,    -- Indian 10-digit mobile
    phone_verified     BOOLEAN      NOT NULL DEFAULT FALSE,
    district_id        INT          NOT NULL,
    latitude           DECIMAL(9,6) NOT NULL,
    longitude          DECIMAL(9,6) NOT NULL,
    last_donation_date DATE NULL,
    next_eligible_date DATE NULL,
    status             VARCHAR(10)  NOT NULL DEFAULT 'Active',
    registered_on      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (blood_group) REFERENCES Blood_Group(group_code),
    FOREIGN KEY (district_id) REFERENCES District(district_id),
    FOREIGN KEY (gender)      REFERENCES Cooldown_Rule(gender),
    CHECK (phone REGEXP '^[6-9][0-9]{9}$'),
    CHECK (status IN ('Active','Inactive','Ineligible')),
    CHECK (latitude  BETWEEN -90  AND 90),
    CHECK (longitude BETWEEN -180 AND 180)
);

CREATE TABLE Blood_Request (
    request_id        INT PRIMARY KEY AUTO_INCREMENT,
    requester_name    VARCHAR(100) NOT NULL,
    requester_phone   VARCHAR(10)  NOT NULL,
    patient_blood_grp VARCHAR(3)   NOT NULL,
    units_needed      INT          NOT NULL,
    hospital_org_id   INT          NOT NULL,             -- district comes from the hospital
    urgency           VARCHAR(10)  NOT NULL DEFAULT 'Urgent',
    status            VARCHAR(10)  NOT NULL DEFAULT 'Open',
    created_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at        DATETIME     NOT NULL,
    FOREIGN KEY (patient_blood_grp) REFERENCES Blood_Group(group_code),
    FOREIGN KEY (hospital_org_id)   REFERENCES Organization(org_id),
    CHECK (requester_phone REGEXP '^[6-9][0-9]{9}$'),
    CHECK (units_needed BETWEEN 1 AND 10),
    CHECK (urgency IN ('Critical','Urgent','Planned')),
    CHECK (status  IN ('Open','Matched','Expired','Cancelled')),
    CHECK (expires_at > created_at)
);

-- One row per donor we ask for one request. Phone numbers are shown to the
-- requester only for rows with status = 'Accepted' (see view v_accepted_contacts).
CREATE TABLE Request_Contact (
    contact_id   INT PRIMARY KEY AUTO_INCREMENT,
    request_id   INT NOT NULL,
    donor_id     INT NOT NULL,
    radius_km    INT NOT NULL,                           -- search radius at which they were reached
    contacted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status       VARCHAR(12) NOT NULL DEFAULT 'Sent',
    responded_at DATETIME NULL,
    UNIQUE (request_id, donor_id),                       -- never spam the same donor twice
    FOREIGN KEY (request_id) REFERENCES Blood_Request(request_id) ON DELETE CASCADE,
    FOREIGN KEY (donor_id)   REFERENCES Donor(donor_id),
    CHECK (radius_km > 0),
    CHECK (status IN ('Sent','Accepted','Declined','No Response'))
);

-- ---------------------------------------------------------------------
--  3. OTP & AUDIT
-- ---------------------------------------------------------------------
-- Mock OTP. In a real deployment the code would be hashed and sent by SMS.
CREATE TABLE Otp_Log (
    otp_id     INT PRIMARY KEY AUTO_INCREMENT,
    phone      VARCHAR(10) NOT NULL,
    purpose    VARCHAR(20) NOT NULL,
    otp_code   CHAR(6)     NOT NULL,
    created_at DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at DATETIME    NOT NULL,
    used       BOOLEAN     NOT NULL DEFAULT FALSE,
    CHECK (purpose IN ('Donor Registration','Blood Request'))
);

CREATE TABLE Audit_Log (
    audit_id   INT PRIMARY KEY AUTO_INCREMENT,
    table_name VARCHAR(40) NOT NULL,
    record_id  INT NOT NULL,
    old_status VARCHAR(20),
    new_status VARCHAR(20),
    changed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ---------------------------------------------------------------------
--  4. INDEXES
-- ---------------------------------------------------------------------
CREATE INDEX idx_org_search      ON Organization (district_id, status, org_type);
CREATE INDEX idx_donor_search    ON Donor (status, blood_group, next_eligible_date);
CREATE INDEX idx_donor_district  ON Donor (district_id);
CREATE INDEX idx_request_status  ON Blood_Request (status, expires_at);
CREATE INDEX idx_contact_request ON Request_Contact (request_id, status);
CREATE INDEX idx_otp_lookup      ON Otp_Log (phone, purpose, used);

-- ---------------------------------------------------------------------
--  5. FUNCTION: great-circle (haversine) distance in km
-- ---------------------------------------------------------------------
DELIMITER $$

CREATE FUNCTION fn_distance_km(lat1 DOUBLE, lon1 DOUBLE, lat2 DOUBLE, lon2 DOUBLE)
RETURNS DOUBLE
DETERMINISTIC
BEGIN
    RETURN 6371 * 2 * ASIN(SQRT(
        POW(SIN(RADIANS(lat2 - lat1) / 2), 2) +
        COS(RADIANS(lat1)) * COS(RADIANS(lat2)) *
        POW(SIN(RADIANS(lon2 - lon1) / 2), 2)));
END$$

-- ---------------------------------------------------------------------
--  6. TRIGGERS
-- ---------------------------------------------------------------------

-- 6.1 Donor must be 18-65 (CHECK cannot use CURDATE(), so a trigger does it)
CREATE TRIGGER trg_donor_bi BEFORE INSERT ON Donor
FOR EACH ROW
BEGIN
    DECLARE v_age INT;
    SET v_age = TIMESTAMPDIFF(YEAR, NEW.dob, CURDATE());
    IF v_age < 18 OR v_age > 65 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Donor age must be between 18 and 65';
    END IF;
END$$

-- 6.2 Audit trail for approval and request status changes
CREATE TRIGGER trg_org_au AFTER UPDATE ON Organization
FOR EACH ROW
BEGIN
    IF NOT (OLD.status <=> NEW.status) THEN
        INSERT INTO Audit_Log (table_name, record_id, old_status, new_status)
        VALUES ('Organization', NEW.org_id, OLD.status, NEW.status);
    END IF;
END$$

CREATE TRIGGER trg_request_au AFTER UPDATE ON Blood_Request
FOR EACH ROW
BEGIN
    IF NOT (OLD.status <=> NEW.status) THEN
        INSERT INTO Audit_Log (table_name, record_id, old_status, new_status)
        VALUES ('Blood_Request', NEW.request_id, OLD.status, NEW.status);
    END IF;
END$$

-- ---------------------------------------------------------------------
--  7. STORED PROCEDURES
-- ---------------------------------------------------------------------

-- 7.1 Mock OTP: generate a code (invalidates prior unused OTPs for same phone & purpose)
CREATE PROCEDURE sp_send_otp(IN p_phone VARCHAR(10), IN p_purpose VARCHAR(20), OUT p_code CHAR(6))
BEGIN
    UPDATE Otp_Log SET used = TRUE
     WHERE phone = p_phone AND purpose = p_purpose AND used = FALSE;

    SET p_code = LPAD(FLOOR(RAND() * 1000000), 6, '0');
    INSERT INTO Otp_Log (phone, purpose, otp_code, expires_at)
    VALUES (p_phone, p_purpose, p_code, DATE_ADD(NOW(), INTERVAL 10 MINUTE));
END$$

CREATE PROCEDURE sp_verify_otp(IN p_phone VARCHAR(10), IN p_purpose VARCHAR(20), IN p_code CHAR(6))
BEGIN
    DECLARE v_id INT DEFAULT NULL;
    SELECT otp_id INTO v_id FROM Otp_Log
     WHERE phone = p_phone AND purpose = p_purpose AND otp_code = p_code
       AND used = FALSE AND expires_at > NOW()
     ORDER BY otp_id DESC LIMIT 1;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid or expired OTP';
    END IF;
    UPDATE Otp_Log SET used = TRUE WHERE otp_id = v_id;
    IF p_purpose = 'Donor Registration' THEN
        UPDATE Donor SET phone_verified = TRUE WHERE phone = p_phone;
    END IF;
END$$

-- 7.2 Create a request (requester must have passed OTP in the last 15 minutes)
CREATE PROCEDURE sp_create_request(
    IN p_name VARCHAR(100), IN p_phone VARCHAR(10), IN p_group VARCHAR(3),
    IN p_units INT, IN p_hospital INT, IN p_urgency VARCHAR(10), IN p_valid_hours INT,
    OUT p_request_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Otp_Log
                    WHERE phone = p_phone AND purpose = 'Blood Request' AND used = TRUE
                      AND created_at > DATE_SUB(NOW(), INTERVAL 15 MINUTE)) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Verify your mobile number with OTP first';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM Organization WHERE org_id = p_hospital AND status = 'Approved') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Hospital not found or not approved';
    END IF;
    INSERT INTO Blood_Request (requester_name, requester_phone, patient_blood_grp, units_needed,
                               hospital_org_id, urgency, expires_at)
    VALUES (p_name, p_phone, p_group, p_units, p_hospital, p_urgency,
            DATE_ADD(NOW(), INTERVAL p_valid_hours HOUR));
    SET p_request_id = LAST_INSERT_ID();
END$$

-- 7.3 Ask every eligible, compatible donor inside the radius (skips anyone already asked)
CREATE PROCEDURE sp_notify_donors(IN p_request_id INT, IN p_radius_km INT)
BEGIN
    DECLARE v_group VARCHAR(3) DEFAULT NULL;
    DECLARE v_lat DECIMAL(9,6);
    DECLARE v_lng DECIMAL(9,6);

    SELECT r.patient_blood_grp, o.latitude, o.longitude INTO v_group, v_lat, v_lng
      FROM Blood_Request r JOIN Organization o ON o.org_id = r.hospital_org_id
     WHERE r.request_id = p_request_id AND r.status = 'Open';
    IF v_group IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Request not found or not open';
    END IF;

    INSERT INTO Request_Contact (request_id, donor_id, radius_km)
    SELECT p_request_id, d.donor_id, p_radius_km
      FROM Donor d
      JOIN Compatibility c ON c.donor_group = d.blood_group AND c.recipient_group = v_group
     WHERE d.status = 'Active' AND d.phone_verified = TRUE
       AND (d.next_eligible_date IS NULL OR d.next_eligible_date <= CURDATE())
       AND fn_distance_km(v_lat, v_lng, d.latitude, d.longitude) <= p_radius_km
       AND NOT EXISTS (SELECT 1 FROM Request_Contact rc
                        WHERE rc.request_id = p_request_id AND rc.donor_id = d.donor_id);
END$$

-- 7.4 Keep widening the radius (25 -> 50 -> 100 km) until enough donors have been asked
CREATE PROCEDURE sp_expand_search(IN p_request_id INT, IN p_min_contacts INT)
BEGIN
    DECLARE v_radius INT DEFAULT 25;
    DECLARE v_count  INT DEFAULT 0;
    WHILE v_radius <= 100 AND v_count < p_min_contacts DO
        CALL sp_notify_donors(p_request_id, v_radius);
        SELECT COUNT(*) INTO v_count FROM Request_Contact WHERE request_id = p_request_id;
        SET v_radius = v_radius * 2;
    END WHILE;
    SELECT v_count AS donors_contacted, v_radius DIV 2 AS radius_reached_km;
END$$

-- 7.5 Donor answers a request. Transaction + row locks so two answers
--     arriving together cannot both "complete" the same request.
CREATE PROCEDURE sp_respond_to_request(IN p_contact_id INT, IN p_response VARCHAR(10))
BEGIN
    DECLARE v_req INT DEFAULT NULL;
    DECLARE v_needed INT DEFAULT NULL;
    DECLARE v_accepted INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_response NOT IN ('Accepted','Declined') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Response must be Accepted or Declined';
    END IF;

    START TRANSACTION;
    SELECT request_id INTO v_req FROM Request_Contact
     WHERE contact_id = p_contact_id AND status = 'Sent' FOR UPDATE;
    IF v_req IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Contact not found or already answered';
    END IF;

    SELECT units_needed INTO v_needed FROM Blood_Request
     WHERE request_id = v_req AND status = 'Open' FOR UPDATE;
    IF v_needed IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Request is no longer open';
    END IF;

    UPDATE Request_Contact SET status = p_response, responded_at = NOW()
     WHERE contact_id = p_contact_id;

    IF p_response = 'Accepted' THEN
        -- one accepted donor = one unit
        SELECT COUNT(*) INTO v_accepted FROM Request_Contact
         WHERE request_id = v_req AND status = 'Accepted';
        IF v_accepted >= v_needed THEN
            UPDATE Blood_Request SET status = 'Matched' WHERE request_id = v_req;
        END IF;
    END IF;
    COMMIT;
END$$

-- 7.6 Housekeeping: expire old requests
CREATE PROCEDURE sp_housekeeping()
BEGIN
    UPDATE Request_Contact rc JOIN Blood_Request r ON r.request_id = rc.request_id
       SET rc.status = 'No Response'
     WHERE rc.status = 'Sent' AND r.status = 'Open' AND r.expires_at < NOW();

    UPDATE Blood_Request SET status = 'Expired'
     WHERE status = 'Open' AND expires_at < NOW();
END$$

-- ---------------------------------------------------------------------
--  8. SCHEDULED EVENT (needs:  SET GLOBAL event_scheduler = ON;)
-- ---------------------------------------------------------------------
CREATE EVENT ev_daily_housekeeping
ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY)
DO CALL sp_housekeeping()$$

DELIMITER ;

-- ---------------------------------------------------------------------
--  9. VIEWS
-- ---------------------------------------------------------------------

-- Requests with hospital and district
CREATE VIEW v_open_requests AS
SELECT r.request_id, r.patient_blood_grp, r.units_needed, r.urgency, r.created_at, r.expires_at,
       o.name AS hospital, d.name AS district
  FROM Blood_Request r
  JOIN Organization o ON o.org_id = r.hospital_org_id
  JOIN District d     ON d.district_id = o.district_id
 WHERE r.status = 'Open';

-- The ONLY place a donor's phone is joined to a request, and only after they accepted
CREATE VIEW v_accepted_contacts AS
SELECT rc.request_id, d.donor_id, d.name AS donor_name, d.phone AS donor_phone, rc.responded_at
  FROM Request_Contact rc JOIN Donor d ON d.donor_id = rc.donor_id
 WHERE rc.status = 'Accepted';
