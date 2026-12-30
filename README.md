# EV Crash Report Database

A MySQL database for crashes that involve electric vehicles. It tracks vehicles, their registration history, crashes, and which vehicles were in each crash. Business rules are enforced inside the database, so an incomplete or impossible report can't be finalized.

![Entity relationship diagram](images/erd.png)

## How a crash report works

Every crash starts as a **draft**, because details like severity and damage are often unknown at first. It can only be **finalized** once it passes every check, and then its list of vehicles is locked.

| Rule | How it's enforced |
|---|---|
| Every vehicle has a unique VIN | Primary key |
| A crash must be in the past | Triggers |
| Registration numbers are unique, and plates can't be blank | Primary key and `CHECK` |
| A finalized crash has at least one vehicle, and a vehicle can't be in two crashes at the same time | Foreign keys and triggers |
| A finalized crash includes at least one EV | Trigger |
| A finalized crash has a recorded severity | Trigger |

## Design

- **Four tables in third normal form (3NF).** Crash details aren't repeated for each vehicle, and vehicle details aren't repeated for each crash.
- **Registration history.** Each registration has `valid_from` and `valid_to` dates, so a vehicle can change plates without duplicating its record.
- **Six triggers** cover the rules that keys and constraints can't.
- **Three composite indexes** support the main lookups: crashes by location and date, registrations by VIN and date, and vehicles by plate and state.

## Example: which plate did each vehicle have at the time of the crash?

```sql
SELECT c.crash_id, c.crash_datetime, v.make, v.model, r.license_plate
FROM CRASH c
JOIN CRASH_VEHICLE cv ON c.crash_id = cv.crash_id
JOIN VEHICLE v ON cv.VIN = v.VIN
LEFT JOIN VEHICLE_REGISTRATION r
  ON v.VIN = r.VIN
  AND DATE(c.crash_datetime) >= r.valid_from
  AND (r.valid_to IS NULL OR DATE(c.crash_datetime) <= r.valid_to)
ORDER BY c.crash_id, v.VIN;
```

| crash_id | crash_datetime | make | model | license_plate |
|---|---|---|---|---|
| 101 | 2026-10-15 14:30:00 | Honda | Accord | XYZ5678 |
| 101 | 2026-10-15 14:30:00 | Tesla | Model S | ABC1234 |
| 102 | 2026-10-18 09:15:00 | Nissan | Leaf | EV2026 |
| 103 | 2026-10-20 18:00:00 | Tesla | Model S | ABC1234 |

## Run it

You need MySQL 8.0.16 or later.

```bash
mysql -u root -p < sql/01_ev_crash_reports.sql
mysql -u root -p --force < sql/02_rule_tests.sql
```

The first file builds the database, adds sample data and runs example queries. It deletes any existing database called `EV_Crash_Reports` first.

The second file tries to break each rule. Most of its statements are meant to fail with an error message, and `--force` keeps it running.

## Limits

- The sample data is made up and small: 3 vehicles and 3 crashes.
- The database doesn't stop two registration periods for the same vehicle from overlapping.

## Credits

This was a team project for a Database Systems course at Texas Tech University, Fall 2026.
