CREATE DATABASE IF NOT EXISTS BloodBank;
USE BloodBank;

CREATE TABLE IF NOT EXISTS User_Account (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    email VARCHAR(100) NOT NULL UNIQUE,
    phone VARCHAR(15) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL
);

CREATE TABLE IF NOT EXISTS Requester (
    requester_id INT PRIMARY KEY AUTO_INCREMENT,
    name VARCHAR(100) NOT NULL,
    phone VARCHAR(15),
    city VARCHAR(100)
);

CREATE TABLE IF NOT EXISTS Donor (
    donor_id INT PRIMARY KEY AUTO_INCREMENT,
    name VARCHAR(100) NOT NULL,
    blood_group VARCHAR(5),
    email VARCHAR(100),
    available BOOLEAN DEFAULT TRUE,
    last_donation_date DATE,
    date_of_birth DATE,
    phone VARCHAR(15),
    city VARCHAR(100),
    pincode VARCHAR(10)
);

CREATE TABLE IF NOT EXISTS Blood_Request (
    request_id INT PRIMARY KEY AUTO_INCREMENT,
    requester_id INT NOT NULL,
    blood_group VARCHAR(5),
    units_required INT NOT NULL,
    city VARCHAR(100),
    units_fulfilled INT DEFAULT 0,
    urgency ENUM('12 hours', '24 hours', '48 hours', '4 days') NOT NULL DEFAULT '24 hours',
    pincode VARCHAR(10),
    request_status VARCHAR(30),
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (requester_id) REFERENCES Requester(requester_id)
);

CREATE TABLE IF NOT EXISTS Request_Donor (
    allocation_id INT PRIMARY KEY AUTO_INCREMENT,
    request_id INT NOT NULL,
    donor_id INT NOT NULL,
    notification_status VARCHAR(30),
    response_status VARCHAR(30),
    units_offered INT,
    FOREIGN KEY (request_id) REFERENCES Blood_Request(request_id),
    FOREIGN KEY (donor_id) REFERENCES Donor(donor_id)
);

CREATE TABLE IF NOT EXISTS Donation (
    donation_id INT PRIMARY KEY AUTO_INCREMENT,
    allocation_id INT NOT NULL,
    units_donated INT,
    donation_date DATE,
    donation_status VARCHAR(30),
    FOREIGN KEY (allocation_id) REFERENCES Request_Donor(allocation_id)
);
