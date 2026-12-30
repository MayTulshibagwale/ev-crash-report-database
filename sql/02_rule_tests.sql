-- Tests for the business rules.
-- Run 01_ev_crash_reports.sql first, then run this file with --force,
-- because the statements marked FAILS are meant to be rejected.
USE EV_Crash_Reports;

-- R1: a VIN can't be used twice. FAILS: duplicate entry
INSERT INTO VEHICLE VALUES ('5YJSA1E26HF000001', 'Tesla', 'Model 3', 2024, 1);

-- R2: a crash can't be in the future. FAILS: Crash date must be in the past
INSERT INTO CRASH (crash_id, crash_datetime, location) VALUES (201, NOW() + INTERVAL 1 DAY, 'Lubbock');

-- R3: a license plate can't be blank. FAILS: chk_license_plate
INSERT INTO VEHICLE_REGISTRATION VALUES ('TX-TEST', '5YJSA1E26HF000001', ' ', 'Texas', '2026-01-01', NULL);

-- R4: a finalized crash needs a vehicle. FAILS: Crash must involve at least one vehicle
INSERT INTO CRASH (crash_id, crash_datetime, location, severity) VALUES (202, '2026-10-21 08:00:00', 'Austin', 'Minor');
UPDATE CRASH SET status = 'FINALIZED' WHERE crash_id = 202;

-- R4: a vehicle can't be in two crashes at the same time. FAILS: Vehicle cannot be in two crashes at the same time
INSERT INTO CRASH (crash_id, crash_datetime, location) VALUES (203, '2026-10-15 14:30:00', 'Austin');
INSERT INTO CRASH_VEHICLE (crash_id, VIN) VALUES (203, '5YJSA1E26HF000001');

-- R5: a finalized crash needs an EV. FAILS: Crash must involve at least one EV
INSERT INTO CRASH_VEHICLE (crash_id, VIN) VALUES (202, '1HGCM82633A004352');
UPDATE CRASH SET status = 'FINALIZED' WHERE crash_id = 202;

-- R6: a finalized crash needs a severity. FAILS: Severity must be determined before finalizing
INSERT INTO CRASH (crash_id, crash_datetime, location) VALUES (204, '2026-10-22 08:00:00', 'Austin');
INSERT INTO CRASH_VEHICLE (crash_id, VIN) VALUES (204, '1N4AZ1CP9KC000002');
UPDATE CRASH SET status = 'FINALIZED' WHERE crash_id = 204;

-- Once a severity is recorded, the same crash can be finalized. WORKS
UPDATE CRASH SET severity = 'Minor' WHERE crash_id = 204;
UPDATE CRASH SET status = 'FINALIZED' WHERE crash_id = 204;
SELECT crash_id, severity, status FROM CRASH WHERE crash_id = 204;

-- A finalized crash is locked. FAILS: Cannot remove vehicles from a finalized crash
DELETE FROM CRASH_VEHICLE WHERE crash_id = 101;

-- Run 01_ev_crash_reports.sql again to reset the sample data.
