USE BloodBank;

START TRANSACTION;

INSERT INTO Requester (requester_id, name, phone, city) VALUES
(1, 'Ananya Rao', '9876501001', 'Jaipur'),
(2, 'Farhan Khan', '9876501002', 'Mumbai'),
(3, 'Meera Kulkarni', '9876501003', 'Pune'),
(4, 'Rohan Das', '9876501004', 'Delhi'),
(5, 'Kavya Nair', '9876501005', 'Bengaluru'),
(6, 'Isha Shah', '9876501006', 'Jaipur'),
(7, 'Arjun Patel', '9876501007', 'Mumbai');

INSERT INTO Donor (
    donor_id, name, blood_group, email, available, last_donation_date,
    date_of_birth, phone, city, pincode
) VALUES
(1, 'Ritu Sharma', 'O+', 'ritu.sharma@example.test', FALSE, '2026-11-27', '1995-04-12', '9876510001', 'Jaipur', '302017'),
(2, 'Kabir Joshi', 'A+', 'kabir.joshi@example.test', TRUE, NULL, '1998-09-03', '9876510002', 'Jaipur', '302019'),
(3, 'Devendra Singh', 'O-', 'devendra.singh@example.test', TRUE, NULL, '1992-01-21', '9876510003', 'Jaipur', '302021'),
(4, 'Sana Qureshi', 'B+', 'sana.qureshi@example.test', TRUE, NULL, '2000-06-15', '9876510004', 'Jaipur', '302017'),
(5, 'Nisha Verma', 'AB+', 'nisha.verma@example.test', TRUE, NULL, '1996-11-08', '9876510005', 'Jaipur', '302015'),
(6, 'Mehul Shah', 'A-', 'mehul.shah@example.test', TRUE, NULL, '1994-03-26', '9876510006', 'Mumbai', '400053'),
(7, 'Zoya Khan', 'AB-', 'zoya.khan@example.test', TRUE, NULL, '1999-12-19', '9876510007', 'Mumbai', '400069'),
(8, 'Aarav Mehta', 'O+', 'aarav.mehta@example.test', FALSE, '2026-11-25', '1993-07-14', '9876510008', 'Mumbai', '400076'),
(9, 'Tanvi Desai', 'B-', 'tanvi.desai@example.test', TRUE, NULL, '1997-02-05', '9876510009', 'Mumbai', '400050'),
(10, 'Pranav Patil', 'O+', 'pranav.patil@example.test', TRUE, NULL, '1995-10-30', '9876510010', 'Pune', '411014'),
(11, 'Aditi Kulkarni', 'A+', 'aditi.kulkarni@example.test', TRUE, NULL, '2001-05-22', '9876510011', 'Pune', '411001'),
(12, 'Omkar Jadhav', 'B+', 'omkar.jadhav@example.test', TRUE, NULL, '1991-08-11', '9876510012', 'Pune', '411038'),
(13, 'Simran Kaur', 'O+', 'simran.kaur@example.test', TRUE, NULL, '1998-04-02', '9876510013', 'Delhi', '110017'),
(14, 'Rahul Bhatia', 'A-', 'rahul.bhatia@example.test', FALSE, '2026-11-22', '1990-12-09', '9876510014', 'Delhi', '110019'),
(15, 'Neha Rao', 'O+', 'neha.rao@example.test', TRUE, NULL, '1996-01-17', '9876510015', 'Bengaluru', '560034'),
(16, 'Imran Ali', 'B+', 'imran.ali@example.test', TRUE, NULL, '1994-06-28', '9876510016', 'Bengaluru', '560068'),
(17, 'Vikram Iyer', 'O-', 'vikram.iyer@example.test', FALSE, '2026-10-25', '1989-03-13', '9876510017', 'Bengaluru', '560076'),
(18, 'Devika Shah', 'O-', 'devika.shah@example.test', FALSE, '2026-11-26', '1997-09-24', '9876510018', 'Mumbai', '400050'),
(19, 'Rhea Menon', 'O-', 'rhea.menon@example.test', TRUE, NULL, '1993-02-18', '9876510019', 'Pune', '411038'),
(20, 'Pradhyuman', 'AB+', 'pradhyuman@gmail.com', TRUE, NULL, NULL, '9876520020', 'Jaipur', NULL),
(21, 'Dhruv Tyagi', 'A+', 'dhruv.tyagi@gmail.com', TRUE, NULL, NULL, '9876520021', 'Jaipur', NULL),
(22, 'Rishi Jangid', 'O+', 'rishi.jangid@gmail.com', TRUE, NULL, NULL, '9876520022', 'Jaipur', NULL),
(23, 'Pendyala Sri Vaibhav', 'O+', 'pendyala.vaibhav@gmail.com', TRUE, NULL, NULL, '9398897495', 'Jaipur', NULL),
(24, 'Shabd', 'B+', 'shabd@gmail.com', TRUE, NULL, NULL, '9876520024', 'Jaipur', NULL),
(25, 'Divyansh Chauhan', 'B-', 'divyansh.chauhan@gmail.com', TRUE, NULL, NULL, '9876520025', 'Jaipur', NULL),
(26, 'Eishit', 'A+', 'eishit@gmail.com', TRUE, NULL, NULL, '9876520026', 'Jaipur', NULL),
(27, 'Ritik', 'O+', 'ritik@gmail.com', TRUE, NULL, NULL, '9876520027', 'Jaipur', NULL),
(28, 'Chanchal', 'AB+', 'chanchal@gmail.com', TRUE, NULL, NULL, '9876520028', 'Jaipur', NULL),
(29, 'Bhanu Singh Khangarot', 'O+', 'bhanu.khangarot@gmail.com', TRUE, NULL, NULL, '9876520029', 'Jaipur', NULL);

INSERT INTO Blood_Request (
    request_id, requester_id, blood_group, units_required, city,
    units_fulfilled, urgency, pincode, request_status, created_at
) VALUES
(1, 1, 'O+', 2, 'Jaipur', 1, '24 hours', '302017', 'Partially Fulfilled', '2026-11-28 09:15:00'),
(2, 6, 'B+', 1, 'Jaipur', 0, '48 hours', '302019', 'Open', '2026-11-29 08:30:00'),
(3, 2, 'AB-', 1, 'Mumbai', 0, '24 hours', '400069', 'Matched', '2026-11-29 07:45:00'),
(4, 7, 'O+', 2, 'Mumbai', 2, '12 hours', '400050', 'Fulfilled', '2026-11-25 12:00:00'),
(5, 3, 'A+', 1, 'Pune', 0, '4 days', '411001', 'Open', '2026-11-29 10:10:00'),
(6, 4, 'A-', 1, 'Delhi', 1, '24 hours', '110019', 'Fulfilled', '2026-11-22 14:20:00'),
(7, 5, 'B+', 2, 'Bengaluru', 0, '48 hours', '560068', 'Open', '2026-11-28 16:40:00'),
(8, 1, 'AB+', 1, 'Jaipur', 0, '4 days', '302015', 'Open', '2026-11-29 11:25:00');

INSERT INTO Request_Donor (
    allocation_id, request_id, donor_id, notification_status,
    response_status, units_offered
) VALUES
(1, 1, 1, 'Delivered', 'Accepted', 1),
(2, 1, 3, 'Sent', 'Pending', 1),
(3, 2, 4, 'Sent', 'Pending', 1),
(4, 3, 7, 'Delivered', 'Accepted', 1),
(5, 3, 6, 'Sent', 'Pending', 1),
(6, 4, 8, 'Delivered', 'Accepted', 1),
(7, 4, 18, 'Delivered', 'Accepted', 1),
(8, 5, 11, 'Sent', 'Pending', 1),
(9, 5, 19, 'Sent', 'Pending', 1),
(10, 6, 14, 'Delivered', 'Accepted', 1),
(11, 7, 16, 'Sent', 'Pending', 1),
(12, 7, 15, 'Sent', 'Pending', 1),
(13, 8, 5, 'Sent', 'Pending', 1),
(14, 8, 2, 'Sent', 'Pending', 1);

INSERT INTO Donation (
    donation_id, allocation_id, units_donated, donation_date, donation_status
) VALUES
(1, 1, 1, '2026-11-27', 'Completed'),
(2, 6, 1, '2026-11-25', 'Completed'),
(3, 7, 1, '2026-11-26', 'Completed'),
(4, 10, 1, '2026-11-22', 'Completed');

COMMIT;
