SET sql_mode = 'STRICT_TRANS_TABLES,ONLY_FULL_GROUP_BY';
SET FOREIGN_KEY_CHECKS = 0;

DROP DATABASE IF EXISTS EV_Crash_Reports;
CREATE DATABASE EV_Crash_Reports;
USE EV_Crash_Reports;

SET FOREIGN_KEY_CHECKS = 1;

-- Tables

CREATE TABLE VEHICLE (
    VIN VARCHAR(17) NOT NULL,
    make VARCHAR(50) NOT NULL,
    model VARCHAR(50) NOT NULL,
    model_year INT NOT NULL,
    is_electric BOOLEAN NOT NULL,

    PRIMARY KEY (VIN),

    CONSTRAINT chk_electric
        CHECK (is_electric IN (0, 1)),

    CONSTRAINT chk_model_year
        CHECK (model_year BETWEEN 1886 AND 2100)
);

CREATE TABLE VEHICLE_REGISTRATION (
    registration_number VARCHAR(20) NOT NULL,
    VIN VARCHAR(17) NOT NULL,
    license_plate VARCHAR(20) NOT NULL,
    registration_state VARCHAR(30) NOT NULL,
    valid_from DATE NOT NULL,
    valid_to DATE NULL,

    PRIMARY KEY (registration_number),

    CONSTRAINT fk_registration_vehicle
        FOREIGN KEY (VIN) REFERENCES VEHICLE(VIN),

    CONSTRAINT chk_registration
        CHECK (TRIM(registration_number) <> ''),

    CONSTRAINT chk_license_plate
        CHECK (TRIM(license_plate) <> ''),

    CONSTRAINT chk_registration_dates
        CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE TABLE CRASH (
    crash_id INT NOT NULL,
    crash_datetime DATETIME NOT NULL,
    location VARCHAR(255) NOT NULL,
    severity VARCHAR(20) NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'DRAFT',

    PRIMARY KEY (crash_id),

    CONSTRAINT chk_crash_status
        CHECK (status IN ('DRAFT', 'FINALIZED'))
);

CREATE TABLE CRASH_VEHICLE (
    crash_id INT NOT NULL,
    VIN VARCHAR(17) NOT NULL,
    damage_level VARCHAR(20) NULL,

    PRIMARY KEY (crash_id, VIN),

    CONSTRAINT fk_crash
        FOREIGN KEY (crash_id) REFERENCES CRASH(crash_id),

    CONSTRAINT fk_vehicle
        FOREIGN KEY (VIN) REFERENCES VEHICLE(VIN)
);

-- Triggers

DELIMITER $$

CREATE TRIGGER trg_crash_date_insert
BEFORE INSERT ON CRASH
FOR EACH ROW
BEGIN
    IF NEW.crash_datetime >= NOW() THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Crash date must be in the past';
    END IF;

    IF NEW.status = 'FINALIZED' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Create crash as DRAFT first';
    END IF;
END$$

CREATE TRIGGER trg_vehicle_crash_time
BEFORE INSERT ON CRASH_VEHICLE
FOR EACH ROW
BEGIN
    DECLARE conflict_count INT DEFAULT 0;
    DECLARE current_status VARCHAR(10);

    SELECT status
    INTO current_status
    FROM CRASH
    WHERE crash_id = NEW.crash_id;

    IF current_status = 'FINALIZED' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Cannot add vehicles to a finalized crash';
    END IF;

    SELECT COUNT(*)
    INTO conflict_count
    FROM CRASH_VEHICLE cv
    JOIN CRASH existing_crash
        ON cv.crash_id = existing_crash.crash_id
    JOIN CRASH new_crash
        ON new_crash.crash_id = NEW.crash_id
    WHERE cv.VIN = NEW.VIN
      AND existing_crash.crash_datetime =
          new_crash.crash_datetime
      AND cv.crash_id <> NEW.crash_id;

    IF conflict_count > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Vehicle cannot be in two crashes at the same time';
    END IF;
END$$

CREATE TRIGGER trg_finalize_crash
BEFORE UPDATE ON CRASH
FOR EACH ROW
BEGIN
    DECLARE vehicle_count INT DEFAULT 0;
    DECLARE ev_count INT DEFAULT 0;

    IF NEW.crash_datetime >= NOW() THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Crash date must be in the past';
    END IF;

    IF NEW.crash_datetime <> OLD.crash_datetime
       AND EXISTS (
           SELECT 1
           FROM CRASH_VEHICLE
           WHERE crash_id = OLD.crash_id
       ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Cannot change crash time after adding vehicles';
    END IF;

    IF OLD.status = 'FINALIZED'
       AND NEW.status <> 'FINALIZED' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Finalized crash cannot return to DRAFT';
    END IF;

    IF NEW.status = 'FINALIZED'
       AND OLD.status = 'DRAFT' THEN

        SELECT
            COUNT(*),
            COALESCE(SUM(v.is_electric = 1), 0)
        INTO vehicle_count, ev_count
        FROM CRASH_VEHICLE cv
        JOIN VEHICLE v
            ON cv.VIN = v.VIN
        WHERE cv.crash_id = NEW.crash_id;

        IF vehicle_count = 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Crash must involve at least one vehicle';
        END IF;

        IF ev_count = 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Crash must involve at least one EV';
        END IF;

        IF NEW.severity IS NULL
           OR TRIM(NEW.severity) = '' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Severity must be determined before finalizing';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_protect_crash_vehicle_delete
BEFORE DELETE ON CRASH_VEHICLE
FOR EACH ROW
BEGIN
    IF (
        SELECT status
        FROM CRASH
        WHERE crash_id = OLD.crash_id
    ) = 'FINALIZED' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Cannot remove vehicles from a finalized crash';
    END IF;
END$$

CREATE TRIGGER trg_protect_crash_vehicle_update
BEFORE UPDATE ON CRASH_VEHICLE
FOR EACH ROW
BEGIN
    IF NEW.crash_id <> OLD.crash_id
       OR NEW.VIN <> OLD.VIN THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Cannot change crash participation keys';
    END IF;
END$$

CREATE TRIGGER trg_protect_ev_status
BEFORE UPDATE ON VEHICLE
FOR EACH ROW
BEGIN
    IF OLD.is_electric = 1
       AND NEW.is_electric = 0
       AND EXISTS (
           SELECT 1
           FROM CRASH_VEHICLE cv
           JOIN CRASH c
               ON c.crash_id = cv.crash_id
           WHERE cv.VIN = OLD.VIN
             AND c.status = 'FINALIZED'
       ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'Cannot change EV status in finalized crash';
    END IF;
END$$

DELIMITER ;

-- Sample data

INSERT INTO VEHICLE
(VIN, make, model, model_year, is_electric)
VALUES
('5YJSA1E26HF000001', 'Tesla', 'Model S', 2023, 1),
('1N4AZ1CP9KC000002', 'Nissan', 'Leaf', 2022, 1),
('1HGCM82633A004352', 'Honda', 'Accord', 2020, 0);

INSERT INTO VEHICLE_REGISTRATION
(registration_number, VIN, license_plate,
 registration_state, valid_from, valid_to)
VALUES
('TX-EV100', '5YJSA1E26HF000001',
 'ABC1234', 'Texas', '2026-01-01', NULL),
('TX-EV200', '1N4AZ1CP9KC000002',
 'EV2026', 'Texas', '2026-01-01', NULL),
('TX-GAS300', '1HGCM82633A004352',
 'XYZ5678', 'Texas', '2026-01-01', NULL);

INSERT INTO CRASH
(crash_id, crash_datetime, location, severity)
VALUES
(101, '2026-10-15 14:30:00', 'Lubbock', 'Moderate'),
(102, '2026-10-18 09:15:00', 'Dallas', 'Minor'),
(103, '2026-10-20 18:00:00', 'Lubbock', 'Minor');

INSERT INTO CRASH_VEHICLE
(crash_id, VIN, damage_level)
VALUES
(101, '5YJSA1E26HF000001', 'Major'),
(101, '1HGCM82633A004352', 'Minor'),
(102, '1N4AZ1CP9KC000002', 'Minor'),
(103, '5YJSA1E26HF000001', NULL);

UPDATE CRASH
SET status = 'FINALIZED'
WHERE crash_id IN (101, 102, 103);

-- Indexes

CREATE INDEX idx_crash_location_datetime
ON CRASH(location, crash_datetime);

CREATE INDEX idx_registration_vin_dates
ON VEHICLE_REGISTRATION(VIN, valid_from, valid_to);

CREATE INDEX idx_registration_plate_state
ON VEHICLE_REGISTRATION(license_plate, registration_state);

-- Verification queries

SELECT
    c.crash_id,
    c.crash_datetime,
    c.location,
    v.VIN,
    r.registration_number,
    r.license_plate,
    v.make,
    v.model,
    v.is_electric,
    cv.damage_level
FROM CRASH c
JOIN CRASH_VEHICLE cv
    ON c.crash_id = cv.crash_id
JOIN VEHICLE v
    ON cv.VIN = v.VIN
LEFT JOIN VEHICLE_REGISTRATION r
    ON v.VIN = r.VIN
    AND DATE(c.crash_datetime) >= r.valid_from
    AND (
        r.valid_to IS NULL
        OR DATE(c.crash_datetime) <= r.valid_to
    )
ORDER BY c.crash_id, v.VIN;

SELECT
    c.crash_id,
    COUNT(cv.VIN) AS total_vehicles,
    COALESCE(SUM(v.is_electric = 1), 0) AS ev_count
FROM CRASH c
LEFT JOIN CRASH_VEHICLE cv
    ON c.crash_id = cv.crash_id
LEFT JOIN VEHICLE v
    ON cv.VIN = v.VIN
WHERE c.status = 'FINALIZED'
GROUP BY c.crash_id
HAVING COUNT(cv.VIN) = 0
    OR COALESCE(SUM(v.is_electric = 1), 0) = 0;

SELECT
    crash_id,
    crash_datetime,
    location,
    severity,
    status
FROM CRASH
WHERE location = 'Lubbock'
  AND crash_datetime >= '2026-10-01'
  AND crash_datetime < '2026-11-01'
ORDER BY crash_datetime;

SELECT
    r.license_plate,
    r.registration_number,
    v.VIN,
    v.make,
    v.model,
    v.model_year
FROM VEHICLE_REGISTRATION r
JOIN VEHICLE v
    ON r.VIN = v.VIN
WHERE r.license_plate = 'ABC1234'
  AND r.registration_state = 'Texas';

SELECT
    VIN,
    registration_number,
    license_plate,
    registration_state,
    DATE_FORMAT(valid_from, '%Y-%m-%d') AS valid_from,
    DATE_FORMAT(valid_to, '%Y-%m-%d') AS valid_to
FROM VEHICLE_REGISTRATION
WHERE VIN = '5YJSA1E26HF000001';

SELECT
    TABLE_NAME,
    INDEX_NAME,
    SEQ_IN_INDEX,
    COLUMN_NAME
FROM information_schema.STATISTICS
WHERE TABLE_SCHEMA = 'EV_Crash_Reports'
  AND INDEX_NAME IN (
      'idx_crash_location_datetime',
      'idx_registration_vin_dates',
      'idx_registration_plate_state'
  )
ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX;

SHOW TABLES;
SHOW TRIGGERS;
