import os
import re
import secrets
from datetime import date

from flask import Flask, jsonify, redirect, render_template, request, session

import pymysql
import db


app = Flask(__name__)
app.config.update(
    SECRET_KEY=os.environ.get("FLASK_SECRET_KEY") or secrets.token_hex(32),
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
)

BLOCKED_SQL_KEYWORDS = re.compile(
    r"\b(DROP\s+DATABASE|DROP\s+TABLE|TRUNCATE|ALTER\s+TABLE)\b",
    re.IGNORECASE,
)

COMPATIBLE_DONOR_GROUPS = {
    "A+": ("A+", "A-", "O+", "O-"),
    "A-": ("A-", "O-"),
    "B+": ("B+", "B-", "O+", "O-"),
    "B-": ("B-", "O-"),
    "AB+": ("A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"),
    "AB-": ("A-", "B-", "AB-", "O-"),
    "O+": ("O+", "O-"),
    "O-": ("O-",),
}
DEMO_LOGIN_OTP = "151972"


def parse_int_param(val, name, default=None, min_val=None, max_val=None, required=False):
    if val is None or val == "":
        if required:
            return None, f"Parameter '{name}' is required."
        return default, None
    try:
        value = int(val)
        if min_val is not None and value < min_val:
            return None, f"Parameter '{name}' must be >= {min_val}."
        if max_val is not None and value > max_val:
            return None, f"Parameter '{name}' must be <= {max_val}."
        return value, None
    except (ValueError, TypeError):
        return None, f"Parameter '{name}' must be a valid integer."


def clean_blood_group(val):
    if not val or not str(val).strip():
        return None
    cleaned = str(val).replace(" ", "+").strip().upper()
    valid_groups = {"A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"}
    return cleaned if cleaned in valid_groups else None


def parse_date_param(val, name, required=False):
    if val is None or val == "":
        if required:
            return None, f"Parameter '{name}' is required."
        return None, None
    try:
        return date.fromisoformat(str(val).strip()), None
    except (TypeError, ValueError):
        return None, f"Parameter '{name}' must be a valid date in YYYY-MM-DD format."


def database_error_message(err):
    return err.args[1] if len(err.args) > 1 else str(err)


def get_request_contacts(request_id):
    return db.query(
        """
        SELECT rd.allocation_id, rd.donor_id, d.name AS donor_name,
               SUBSTRING_INDEX(d.name, ' ', 1) AS donor_first_name,
               d.blood_group, rd.notification_status, rd.response_status,
               rd.units_offered,
               CASE
                   WHEN rd.response_status IS NULL OR rd.response_status = 'Pending'
                       THEN rd.notification_status
                   ELSE rd.response_status
               END AS status
          FROM Request_Donor rd
          JOIN Donor d ON d.donor_id = rd.donor_id
         WHERE rd.request_id = %s
         ORDER BY rd.allocation_id;
        """,
        (request_id,),
    )


@app.route("/")
def index():
    if not session.get("user_id"):
        return render_template("login.html")
    registered_donor = None
    donor_id = session.get("donor_id")
    phone = session.get("phone")
    if donor_id or phone:
        rows = db.query(
            """
            SELECT donor_id, name, blood_group, phone, city
              FROM Donor
             WHERE (%s IS NOT NULL AND donor_id = %s)
                OR (%s IS NOT NULL AND phone = %s)
             LIMIT 1;
            """,
            (donor_id, donor_id, phone, phone),
        )
        if rows:
            registered_donor = rows[0]
            session["donor_id"] = registered_donor["donor_id"]
    return render_template("index.html", registered_donor=registered_donor)


@app.before_request
def require_login():
    public_endpoints = {
        "index",
        "register_account",
        "otp_login",
        "logout",
        "static",
    }
    if request.endpoint not in public_endpoints and not session.get("user_id"):
        if request.path.startswith("/api/"):
            return jsonify({"success": False, "error_message": "Please sign in to continue."}), 401
        return redirect("/")


@app.route("/api/auth/register", methods=["POST"])
def register_account():
    data = request.get_json(silent=True) or {}
    name = (data.get("name") or "").strip()
    phone = (data.get("phone") or "").strip()
    city = (data.get("city") or "").strip()
    if not name or len(name) > 100:
        return jsonify({"success": False, "error_message": "Enter a valid name (max 100 characters)."}), 400
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({"success": False, "error_message": "Enter a valid 10-digit Indian phone number."}), 400
    if not city or len(city) > 100:
        return jsonify({"success": False, "error_message": "Enter a valid city (max 100 characters)."}), 400

    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO Requester (name, phone, city)
                VALUES (%s, %s, %s);
                """,
                (name, phone, city),
            )
            requester_id = cursor.lastrowid
        conn.commit()
        session.clear()
        session["user_id"] = requester_id
        session["requester_id"] = requester_id
        session["name"] = name
        session["phone"] = phone
        return jsonify({"success": True, "message": "Account created successfully."})
    except pymysql.err.IntegrityError as err:
        conn.rollback()
        if err.args and err.args[0] == 1062:
            return jsonify({
                "success": False,
                "error_message": "An account with that phone number already exists.",
            }), 409
        app.logger.exception("Account registration failed")
        return jsonify({"success": False, "error_message": "Account creation failed. Please try again."}), 500
    except pymysql.MySQLError as err:
        conn.rollback()
        app.logger.exception("Account registration failed")
        return jsonify({"success": False, "error_message": "Account creation failed. Please try again."}), 500
    finally:
        conn.close()


@app.route("/api/auth/otp-login", methods=["POST"])
def otp_login():
    data = request.get_json(silent=True) or {}
    phone = (data.get("phone") or "").strip()
    otp = (data.get("otp") or "").strip()
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({"success": False, "error_message": "Enter a valid 10-digit Indian phone number."}), 400
    if otp != DEMO_LOGIN_OTP:
        return jsonify({"success": False, "error_message": "Invalid OTP."}), 401

    users = db.query(
        "SELECT requester_id, name, phone FROM Requester WHERE phone = %s LIMIT 1;",
        (phone,),
    )
    if not users:
        return jsonify({"success": False, "error_message": "No account was found for that phone number."}), 401

    session.clear()
    session["user_id"] = users[0]["requester_id"]
    session["requester_id"] = users[0]["requester_id"]
    session["name"] = users[0]["name"]
    session["phone"] = users[0]["phone"]
    return jsonify({"success": True, "message": "Signed in successfully."})


@app.route("/api/auth/logout", methods=["POST"])
def logout():
    session.clear()
    return jsonify({"success": True})


@app.route("/api/locations")
def get_locations():
    cities = db.query(
        """
        SELECT city FROM Requester WHERE city IS NOT NULL AND city <> ''
        UNION
        SELECT city FROM Donor WHERE city IS NOT NULL AND city <> ''
        UNION
        SELECT city FROM Blood_Request WHERE city IS NOT NULL AND city <> ''
        ORDER BY city;
        """
    )
    return jsonify({"cities": cities})


@app.route("/api/open-requests")
def get_open_requests():
    rows = db.query(
        """
        SELECT br.request_id, r.name AS requester_name, br.blood_group,
               br.units_required, br.units_fulfilled, br.city, br.pincode,
               br.urgency, br.request_status, br.created_at,
               (SELECT COUNT(*) FROM Request_Donor rd
                 WHERE rd.request_id = br.request_id) AS contacted_count,
               (SELECT COUNT(*) FROM Request_Donor rd
                 WHERE rd.request_id = br.request_id
                   AND rd.response_status = 'Accepted') AS accepted_count
          FROM Blood_Request br
          JOIN Requester r ON r.requester_id = br.requester_id
         WHERE br.request_status = 'Open'
         ORDER BY br.request_id DESC
         LIMIT 20;
        """
    )
    return jsonify(rows)


@app.route("/api/otp/send", methods=["POST"])
def send_otp():
    data = request.get_json(silent=True) or {}
    phone = (data.get("phone") or "").strip()
    purpose = (data.get("purpose") or "Blood Request").strip()
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({
            "success": False,
            "error_message": "Invalid Indian 10-digit mobile number (starts with 6-9).",
        }), 400
    if purpose not in ("Donor Registration", "Blood Request"):
        return jsonify({
            "success": False,
            "error_message": "Purpose must be 'Donor Registration' or 'Blood Request'.",
        }), 400
    return jsonify({
        "success": False,
        "error_message": "OTP verification is not available; registration and requests are created directly.",
    }), 410


@app.route("/api/otp/verify", methods=["POST"])
def verify_otp():
    data = request.get_json(silent=True) or {}
    phone = (data.get("phone") or "").strip()
    purpose = (data.get("purpose") or "").strip()
    code = (data.get("otp_code") or "").strip()
    if not phone or not code or not purpose:
        return jsonify({
            "success": False,
            "error_message": "Phone, purpose, and otp_code are required.",
        }), 400
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({"success": False, "error_message": "Invalid phone format."}), 400
    if purpose not in ("Donor Registration", "Blood Request"):
        return jsonify({"success": False, "error_message": "Invalid purpose."}), 400
    if not re.fullmatch(r"[0-9]{6}", code):
        return jsonify({"success": False, "error_message": "otp_code must contain 6 digits."}), 400
    return jsonify({
        "success": False,
        "error_message": "OTP verification is not available; no verification code is stored.",
    }), 410


@app.route("/api/donor/register", methods=["POST"])
def register_donor():
    data = request.get_json(silent=True) or {}
    physical_check = data.get("physical_check")
    if (
        not isinstance(physical_check, list)
        or len(physical_check) != 9
        or any(type(answer) is not bool for answer in physical_check)
    ):
        return jsonify({
            "success": False,
            "error_message": "Complete the eligibility check before registering.",
        }), 400

    name = (data.get("name") or "").strip()
    blood_group = clean_blood_group(data.get("blood_group"))
    email = (data.get("email") or "").strip() or None
    phone = (data.get("phone") or "").strip()
    city = (data.get("city") or "").strip()
    pincode = (data.get("pincode") or "").strip() or None
    dob, err = parse_date_param(data.get("date_of_birth"), "date_of_birth", required=True)
    if err:
        return jsonify({"success": False, "error_message": err}), 400
    last_donation_date, err = parse_date_param(
        data.get("last_donation_date"), "last_donation_date"
    )
    if err:
        return jsonify({"success": False, "error_message": err}), 400

    if not name or not blood_group or not phone or not city:
        return jsonify({
            "success": False,
            "error_message": "Name, date of birth, blood group, phone, and city are required.",
        }), 400
    if len(name) > 100:
        return jsonify({"success": False, "error_message": "Name must be at most 100 characters."}), 400
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({
            "success": False,
            "error_message": "Phone number must be a valid 10-digit Indian mobile (starts with 6-9).",
        }), 400
    if email and len(email) > 100:
        return jsonify({"success": False, "error_message": "Email must be at most 100 characters."}), 400
    if len(city) > 100:
        return jsonify({"success": False, "error_message": "City must be at most 100 characters."}), 400
    if pincode and len(pincode) > 10:
        return jsonify({"success": False, "error_message": "Pincode must be at most 10 characters."}), 400

    today = date.today()
    if dob > today:
        return jsonify({"success": False, "error_message": "Date of birth cannot be in the future."}), 400
    age = today.year - dob.year - ((today.month, today.day) < (dob.month, dob.day))
    if age < 18 or age > 65:
        return jsonify({
            "success": False,
            "error_message": "Donor age must be between 18 and 65.",
        }), 400
    if last_donation_date and last_donation_date > today:
        return jsonify({
            "success": False,
            "error_message": "Last donation date cannot be in the future.",
        }), 400

    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT donor_id FROM Donor WHERE phone = %s LIMIT 1;",
                (phone,),
            )
            existing = cursor.fetchone()
            if existing:
                conn.rollback()
                session["donor_id"] = existing["donor_id"]
                return jsonify({
                    "success": False,
                    "error_message": "You've already been registered as a donor.",
                }), 409

            cursor.execute(
                """
                INSERT INTO Donor
                    (name, blood_group, email, available, last_donation_date,
                     date_of_birth, phone, city, pincode)
                VALUES (%s, %s, %s, TRUE, %s, %s, %s, %s, %s);
                """,
                (name, blood_group, email, last_donation_date, dob, phone, city, pincode),
            )
            donor_id = cursor.lastrowid
        conn.commit()
        session["donor_id"] = donor_id
        return jsonify({
            "success": True,
            "donor_id": donor_id,
            "name": name,
            "blood_group": blood_group,
            "phone": phone,
            "city": city,
            "message": "Donor registered successfully.",
        })
    except pymysql.MySQLError as err:
        conn.rollback()
        return jsonify({"success": False, "error_message": database_error_message(err)}), 400
    finally:
        conn.close()


@app.route("/api/request/create", methods=["POST"])
def create_request():
    data = request.get_json(silent=True) or {}
    name = (data.get("requester_name") or "").strip()
    phone = (data.get("requester_phone") or "").strip()
    city = (data.get("city") or "").strip()
    pincode = (data.get("pincode") or "").strip() or None
    blood_group = clean_blood_group(data.get("blood_group"))
    units, err = parse_int_param(
        data.get("units_required"), "units_required", required=True, min_val=1, max_val=10
    )
    if err:
        return jsonify({"success": False, "error_message": err}), 400
    urgency = (data.get("urgency") or "24 hours").strip()
    valid_durations = {"12 hours", "24 hours", "48 hours", "4 days"}

    if not blood_group:
        return jsonify({
            "success": False,
            "error_message": "Valid blood group (A+, A-, B+, B-, AB+, AB-, O+, O-) is required.",
        }), 400
    if not name or not phone or not city:
        return jsonify({
            "success": False,
            "error_message": "Requester name, phone, and city are required.",
        }), 400
    if len(name) > 100:
        return jsonify({"success": False, "error_message": "Requester name must be at most 100 characters."}), 400
    if not re.fullmatch(r"[6-9][0-9]{9}", phone):
        return jsonify({"success": False, "error_message": "Invalid phone format."}), 400
    if len(city) > 100:
        return jsonify({"success": False, "error_message": "City must be at most 100 characters."}), 400
    if pincode and len(pincode) > 10:
        return jsonify({"success": False, "error_message": "Pincode must be at most 10 characters."}), 400
    if urgency not in valid_durations:
        return jsonify({
            "success": False,
            "error_message": "Request validity must be 12 hours, 24 hours, 48 hours, or 4 days.",
        }), 400

    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT requester_id FROM Requester WHERE phone = %s LIMIT 1;",
                (phone,),
            )
            existing = cursor.fetchone()
            if existing:
                requester_id = existing["requester_id"]
                cursor.execute(
                    "UPDATE Requester SET name = %s, city = %s WHERE requester_id = %s;",
                    (name, city, requester_id),
                )
            else:
                cursor.execute(
                    "INSERT INTO Requester (name, phone, city) VALUES (%s, %s, %s);",
                    (name, phone, city),
                )
                requester_id = cursor.lastrowid
            cursor.execute(
                """
                INSERT INTO Blood_Request
                    (requester_id, blood_group, units_required, city,
                     units_fulfilled, urgency, pincode, request_status)
                VALUES (%s, %s, %s, %s, 0, %s, %s, 'Open');
                """,
                (requester_id, blood_group, units, city, urgency, pincode),
            )
            request_id = cursor.lastrowid
        conn.commit()
        return jsonify({
            "success": True,
            "request_id": request_id,
            "message": "Blood request created successfully.",
        })
    except pymysql.MySQLError as err:
        conn.rollback()
        return jsonify({"success": False, "error_message": database_error_message(err)}), 400
    finally:
        conn.close()


@app.route("/api/request/expand-search", methods=["POST"])
def expand_search():
    data = request.get_json(silent=True) or {}
    request_id, err = parse_int_param(data.get("request_id"), "request_id", required=True, min_val=1)
    if err:
        return jsonify({"success": False, "error_message": err}), 400
    min_contacts, err = parse_int_param(
        data.get("min_contacts"), "min_contacts", default=4, min_val=1, max_val=20
    )
    if err:
        return jsonify({"success": False, "error_message": err}), 400

    rows = db.query(
        """
        SELECT request_id, blood_group, units_required, units_fulfilled, city,
               request_status
          FROM Blood_Request
         WHERE request_id = %s;
        """,
        (request_id,),
    )
    if not rows:
        return jsonify({"success": False, "error_message": "Request not found."}), 404
    blood_request = rows[0]
    if blood_request["request_status"] != "Open":
        return jsonify({
            "success": False,
            "error_message": "Donors can only be matched to open requests.",
        }), 409
    if blood_request["blood_group"] not in COMPATIBLE_DONOR_GROUPS:
        return jsonify({
            "success": False,
            "error_message": "The request has an invalid blood group.",
        }), 400

    remaining_units = max(
        0, int(blood_request["units_required"]) - int(blood_request["units_fulfilled"] or 0)
    )
    target_count = remaining_units + 3 if remaining_units > 0 else 0
    compatible_groups = COMPATIBLE_DONOR_GROUPS[blood_request["blood_group"]]
    group_placeholders = ", ".join(["%s"] * len(compatible_groups))
    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                f"""
                SELECT d.donor_id
                  FROM Donor d
                  LEFT JOIN Request_Donor rd
                    ON rd.request_id = %s AND rd.donor_id = d.donor_id
                 WHERE d.city = %s
                   AND d.blood_group IN ({group_placeholders})
                   AND d.available = TRUE
                   AND rd.allocation_id IS NULL
                 ORDER BY d.donor_id
                 LIMIT %s;
                """,
                (request_id, blood_request["city"], *compatible_groups, target_count),
            )
            donor_rows = cursor.fetchall()
            for donor_row in donor_rows:
                cursor.execute(
                    """
                    INSERT INTO Request_Donor
                        (request_id, donor_id, notification_status,
                         response_status, units_offered)
                    VALUES (%s, %s, 'Sent', 'Pending', 1);
                    """,
                    (request_id, donor_row["donor_id"]),
                )
        conn.commit()
    except pymysql.MySQLError as err:
        conn.rollback()
        return jsonify({"success": False, "error_message": database_error_message(err)}), 400
    finally:
        conn.close()

    contacts = get_request_contacts(request_id)
    return jsonify({
        "success": True,
        "donors_contacted": len(donor_rows),
        "city": blood_request["city"],
        "contacts": contacts,
    })


@app.route("/api/request/<int:request_id>/status")
def get_request_status(request_id):
    req_rows = db.query(
        """
        SELECT br.request_id, r.name AS requester_name, br.blood_group,
               br.units_required, br.units_fulfilled, br.urgency,
               br.request_status, br.created_at, br.city, br.pincode
          FROM Blood_Request br
          JOIN Requester r ON r.requester_id = br.requester_id
         WHERE br.request_id = %s;
        """,
        (request_id,),
    )
    if not req_rows:
        return jsonify({"success": False, "error_message": "Request not found"}), 404

    contacts = get_request_contacts(request_id)
    accepted_donors = db.query(
        """
        SELECT rd.allocation_id, d.donor_id, d.name AS donor_name,
               d.phone AS donor_phone, d.blood_group, rd.units_offered,
               dn.donation_id, dn.donation_status, dn.units_donated, dn.donation_date
          FROM Request_Donor rd
          JOIN Donor d ON d.donor_id = rd.donor_id
          LEFT JOIN Donation dn ON dn.allocation_id = rd.allocation_id
         WHERE rd.request_id = %s
           AND rd.response_status = 'Accepted'
         ORDER BY rd.allocation_id;
        """,
        (request_id,),
    )
    return jsonify({
        "success": True,
        "request": req_rows[0],
        "contacts": contacts,
        "accepted_donors": accepted_donors,
    })


@app.route("/api/request/respond", methods=["POST"])
def respond_request():
    data = request.get_json(silent=True) or {}
    allocation_id, err = parse_int_param(
        data.get("allocation_id", data.get("contact_id")),
        "allocation_id",
        required=True,
        min_val=1,
    )
    if err:
        return jsonify({"success": False, "error_message": err}), 400
    response_status = (data.get("response_status", data.get("response")) or "").strip().capitalize()
    if response_status not in ("Accepted", "Declined"):
        return jsonify({
            "success": False,
            "error_message": "Response must be 'Accepted' or 'Declined'.",
        }), 400

    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT br.request_id, br.units_required
                  FROM Request_Donor rd
                  JOIN Blood_Request br ON br.request_id = rd.request_id
                 WHERE rd.allocation_id = %s
                   AND rd.response_status = 'Pending'
                   AND br.request_status = 'Open'
                 FOR UPDATE;
                """,
                (allocation_id,),
            )
            req_info = cursor.fetchone()
            if not req_info:
                conn.rollback()
                return jsonify({
                    "success": False,
                    "error_message": "Allocation not found or already answered.",
                }), 404

            cursor.execute(
                "UPDATE Request_Donor SET response_status = %s WHERE allocation_id = %s;",
                (response_status, allocation_id),
            )
            if response_status == "Accepted":
                cursor.execute(
                    """
                    SELECT COALESCE(SUM(units_offered), 0) AS accepted_units
                      FROM Request_Donor
                     WHERE request_id = %s AND response_status = 'Accepted';
                    """,
                    (req_info["request_id"],),
                )
                accepted_units = cursor.fetchone()["accepted_units"]
                if accepted_units >= req_info["units_required"]:
                    cursor.execute(
                        "UPDATE Blood_Request SET request_status = 'Matched' WHERE request_id = %s;",
                        (req_info["request_id"],),
                    )
            cursor.execute(
                "SELECT request_status FROM Blood_Request WHERE request_id = %s;",
                (req_info["request_id"],),
            )
            request_status = cursor.fetchone()["request_status"]
        conn.commit()
        return jsonify({
            "success": True,
            "message": f"Response '{response_status}' recorded successfully.",
            "request_id": req_info["request_id"],
            "request_status": request_status,
        })
    except pymysql.MySQLError as err:
        conn.rollback()
        return jsonify({"success": False, "error_message": database_error_message(err)}), 400
    finally:
        conn.close()


@app.route("/api/request/confirm-donation", methods=["POST"])
def confirm_donation():
    data = request.get_json(silent=True) or {}
    allocation_id, err = parse_int_param(
        data.get("allocation_id"), "allocation_id", required=True, min_val=1
    )
    if err:
        return jsonify({"success": False, "error_message": err}), 400
    donated = bool(data.get("donated", False))

    conn = db.get_connection(autocommit=False)
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT rd.allocation_id, rd.request_id, rd.donor_id, rd.units_offered,
                       br.units_required, br.request_status
                  FROM Request_Donor rd
                  JOIN Blood_Request br ON br.request_id = rd.request_id
                 WHERE rd.allocation_id = %s
                   AND rd.response_status = 'Accepted'
                 FOR UPDATE;
                """,
                (allocation_id,),
            )
            alloc = cursor.fetchone()
            if not alloc:
                conn.rollback()
                return jsonify({
                    "success": False,
                    "error_message": "Accepted donor allocation not found.",
                }), 404

            cursor.execute(
                "SELECT donation_id FROM Donation WHERE allocation_id = %s LIMIT 1;",
                (allocation_id,),
            )
            if cursor.fetchone():
                conn.rollback()
                return jsonify({
                    "success": False,
                    "error_message": "Donation has already been recorded for this donor.",
                }), 409

            if donated:
                units = int(alloc["units_offered"] or 1)
                cursor.execute(
                    """
                    INSERT INTO Donation (allocation_id, units_donated, donation_date, donation_status)
                    VALUES (%s, %s, CURDATE(), 'Completed');
                    """,
                    (allocation_id, units),
                )
                cursor.execute(
                    """
                    UPDATE Donor
                       SET last_donation_date = CURDATE(),
                           available = FALSE
                     WHERE donor_id = %s;
                    """,
                    (alloc["donor_id"],),
                )
                cursor.execute(
                    """
                    SELECT COALESCE(SUM(dn.units_donated), 0) AS fulfilled
                      FROM Donation dn
                      JOIN Request_Donor rd ON rd.allocation_id = dn.allocation_id
                     WHERE rd.request_id = %s
                       AND dn.donation_status = 'Completed';
                    """,
                    (alloc["request_id"],),
                )
                fulfilled = int(cursor.fetchone()["fulfilled"])
                new_status = (
                    "Fulfilled"
                    if fulfilled >= int(alloc["units_required"])
                    else "Partially Fulfilled"
                )
                cursor.execute(
                    """
                    UPDATE Blood_Request
                       SET units_fulfilled = %s,
                           request_status = %s
                     WHERE request_id = %s;
                    """,
                    (fulfilled, new_status, alloc["request_id"]),
                )
            else:
                cursor.execute(
                    """
                    INSERT INTO Donation (allocation_id, units_donated, donation_date, donation_status)
                    VALUES (%s, 0, CURDATE(), 'Not Completed');
                    """,
                    (allocation_id,),
                )
                new_status = alloc["request_status"]

        conn.commit()
        return jsonify({
            "success": True,
            "message": "Donation confirmed and donor record updated." if donated else "Recorded as not donated.",
            "request_id": alloc["request_id"],
            "request_status": new_status,
        })
    except pymysql.MySQLError as err:
        conn.rollback()
        return jsonify({"success": False, "error_message": database_error_message(err)}), 400
    finally:
        conn.close()


PRESET_QUERIES = [
    {
        "category": "Donors",
        "title": "Available donors",
        "sql": "SELECT donor_id, name, blood_group, city FROM Donor WHERE available = TRUE ORDER BY donor_id;",
    },
    {
        "category": "Requests",
        "title": "Open blood requests",
        "sql": """SELECT request_id, requester_id, blood_group, units_required,
       units_fulfilled, city, urgency, request_status, created_at
  FROM Blood_Request
 WHERE request_status = 'Open'
 ORDER BY request_id DESC;""",
    },
    {
        "category": "Allocations",
        "title": "Request and donor responses",
        "sql": """SELECT rd.allocation_id, rd.request_id, rd.donor_id,
       rd.notification_status, rd.response_status, rd.units_offered
  FROM Request_Donor rd
 ORDER BY rd.allocation_id;""",
    },
    {
        "category": "Donations",
        "title": "Recorded donations",
        "sql": """SELECT donation_id, allocation_id, units_donated,
       donation_date, donation_status
  FROM Donation
 ORDER BY donation_id;""",
    },
]


@app.route("/api/demo-queries")
def get_demo_queries():
    return jsonify(PRESET_QUERIES)


@app.route("/api/execute-sql", methods=["POST"])
def execute_sql():
    data = request.get_json(silent=True) or {}
    sql = (data.get("sql") or "").strip()
    if not sql:
        return jsonify({"success": False, "error_message": "SQL query cannot be empty."}), 400
    if BLOCKED_SQL_KEYWORDS.search(sql):
        return jsonify({
            "success": False,
            "error_message": (
                "Destructive SQL commands (DROP DATABASE/TABLE, TRUNCATE, "
                "ALTER TABLE) are blocked in this console for safety."
            ),
        }), 403
    result = db.execute_raw(sql)
    return jsonify(result)


if __name__ == "__main__":
    cfg = db.load_config()
    server_cfg = cfg.get("server", {})
    app.run(
        host=server_cfg.get("host", "127.0.0.1"),
        port=int(server_cfg.get("port", 5000)),
        debug=server_cfg.get("debug", True),
        use_reloader=False,
    )
