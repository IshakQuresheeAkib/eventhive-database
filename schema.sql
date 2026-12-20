BEGIN;

CREATE TABLE users (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL,
    email text NOT NULL UNIQUE,
    password text NOT NULL,
    role text NOT NULL DEFAULT 'attendee' CHECK (role IN ('attendee', 'organizer')),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE events (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title text NOT NULL,
    description text NOT NULL,
    category text NOT NULL,
    date timestamptz NOT NULL,
    location text NOT NULL,
    total_seats integer NOT NULL CHECK (total_seats > 0),
    available_seats integer NOT NULL
        CONSTRAINT available_seats_in_range CHECK (available_seats BETWEEN 0 AND total_seats),
    price numeric(12, 2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'::numeric),
    organizer_id integer NOT NULL REFERENCES users (id),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE bookings (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id integer NOT NULL REFERENCES events (id),
    attendee_id integer NOT NULL REFERENCES users (id),
    tickets_booked integer NOT NULL CHECK (tickets_booked >= 1),
    total_price numeric(22, 2) NOT NULL CHECK (total_price >= 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX bookings_event_id_idx ON bookings (event_id);

CREATE FUNCTION update_user() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.role = 'organizer' AND NEW.role <> OLD.role AND EXISTS (
        SELECT 1 FROM events WHERE organizer_id = OLD.id
    ) THEN
        RAISE EXCEPTION 'Reassign the user''s events before changing their organizer role'
            USING ERRCODE = 'check_violation';
    END IF;

    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;

CREATE TRIGGER users_before_update
BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION update_user();

CREATE FUNCTION update_event() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.organizer_id IS DISTINCT FROM OLD.organizer_id THEN
        -- A concurrent role change must see the assignment or retry.
        UPDATE users SET updated_at = clock_timestamp()
        WHERE id = NEW.organizer_id AND role = 'organizer';
        IF NOT FOUND THEN
            RAISE EXCEPTION 'An event must belong to a user with the organizer role'
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF TG_OP = 'INSERT' THEN
        NEW.available_seats := NEW.total_seats;
    ELSE
        NEW.available_seats := NEW.total_seats - COALESCE((
            SELECT SUM(tickets_booked)
            FROM bookings
            WHERE event_id = OLD.id AND status = 'confirmed'
        ), 0);
        NEW.updated_at := clock_timestamp();
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER events_before_write
BEFORE INSERT OR UPDATE ON events
FOR EACH ROW EXECUTE FUNCTION update_event();

CREATE FUNCTION update_booking() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    booked_event events%ROWTYPE;
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Cancel the booking to preserve its history'
            USING ERRCODE = 'check_violation';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF ROW(NEW.id, NEW.event_id, NEW.attendee_id, NEW.tickets_booked, NEW.total_price, NEW.created_at)
            IS DISTINCT FROM
            ROW(OLD.id, OLD.event_id, OLD.attendee_id, OLD.tickets_booked, OLD.total_price, OLD.created_at)
            OR (OLD.status = 'cancelled' AND NEW.status IS DISTINCT FROM OLD.status)
        THEN
            RAISE EXCEPTION 'Booking details are fixed and cancellations are final'
                USING ERRCODE = 'check_violation';
        END IF;

        NEW.updated_at := clock_timestamp();
        RETURN NEW;
    END IF;

    IF NEW.status IS DISTINCT FROM 'confirmed' THEN
        RAISE EXCEPTION 'New bookings must be confirmed'
            USING ERRCODE = 'check_violation';
    END IF;

    -- Serialize bookings and price/capacity changes for the same event.
    SELECT * INTO booked_event FROM events WHERE id = NEW.event_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Event % does not exist', NEW.event_id USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF NEW.attendee_id = booked_event.organizer_id THEN
        RAISE EXCEPTION 'Organizers cannot book their own events'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.tickets_booked > booked_event.available_seats THEN
        RAISE EXCEPTION 'Event % has too few available seats', NEW.event_id
            USING ERRCODE = 'check_violation';
    END IF;

    NEW.total_price := NEW.tickets_booked * booked_event.price;
    RETURN NEW;
END;
$$;

CREATE TRIGGER bookings_before_write
BEFORE INSERT OR UPDATE OR DELETE ON bookings
FOR EACH ROW EXECUTE FUNCTION update_booking();

CREATE FUNCTION refresh_event_seats() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    -- Recalculate after the booking change is visible to the event trigger.
    UPDATE events SET available_seats = available_seats WHERE id = NEW.event_id;
    RETURN NULL;
END;
$$;

CREATE TRIGGER booking_created
AFTER INSERT ON bookings
FOR EACH ROW EXECUTE FUNCTION refresh_event_seats();

CREATE TRIGGER booking_status_changed
AFTER UPDATE ON bookings
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION refresh_event_seats();

COMMIT;
