# EventHive | PostgreSQL Event Booking

## Project overview

EventHive tracks users, the events they organize, and the tickets they book. It keeps cancelled bookings in the booking history and stores the original booking total so that later price changes leave past sales totals intact.

## Design considerations

- Each table uses an automatically generated integer primary key. Event titles may repeat, and a user may book the same event several times.
- Event times use `timestamptz` to represent a specific instant. Query 3 uses a fixed Dhaka cutoff with the UTC+06:00 offset.
- Prices are stored as exact decimals in Bangladeshi taka (BDT). PostgreSQL computes the booking total from the event price when the booking is created.
- An event starts with its full capacity available. PostgreSQL locks the event during booking and recalculates availability from confirmed ticket quantities when a booking is made or cancelled. Its seat constraint rejects any change that would put availability out of range.
- Each event belongs to an organizer. Users of either role can book, and an organizer can only book events run by somebody else. A confirmed booking can be cancelled once. The booking remains in history and its seats become available again.

## Table attributes

All columns are required. Each table has the following columns.

| Column | PostgreSQL type | Rule |
| --- | --- | --- |
| `id` | `integer` | Primary key, generated as identity |
| `created_at` | `timestamptz` | Defaults to `CURRENT_TIMESTAMP` |
| `updated_at` | `timestamptz` | Defaults to `CURRENT_TIMESTAMP` and refreshes on every update |

### Users

| Column | PostgreSQL type | Rule |
| --- | --- | --- |
| `name` | `text` | Display name |
| `email` | `text` | Unique |
| `password` | `text` | Stores the password hash supplied by the caller |
| `role` | `text` | `attendee` (default) or `organizer` |

### Events

| Column | PostgreSQL type | Rule |
| --- | --- | --- |
| `title` | `text` | Event title |
| `description` | `text` | Event details |
| `category` | `text` | Event category, such as `tech` |
| `date` | `timestamptz` | Event start time |
| `location` | `text` | Venue or online location |
| `total_seats` | `integer` | Greater than zero |
| `available_seats` | `integer` | Starts at `total_seats` and stays between zero and `total_seats` |
| `price` | `numeric(12,2)` | Finite, nonnegative ticket price |
| `organizer_id` | `integer` | Foreign key to `users.id` with role `organizer` |

### Bookings

| Column | PostgreSQL type | Rule |
| --- | --- | --- |
| `event_id` | `integer` | Foreign key to `events.id` |
| `attendee_id` | `integer` | Foreign key to `users.id` |
| `tickets_booked` | `integer` | At least one, no more than the available seats when booked |
| `total_price` | `numeric(22,2)` | Ticket quantity × price at booking time |
| `status` | `text` | Starts as `confirmed` and may change to `cancelled` |

## Table relationships

| Foreign key | 1:N direction | N:1 direction |
| --- | --- | --- |
| `events.organizer_id` | One organizer can run zero or more events | Each event has exactly one organizer |
| `bookings.attendee_id` | One user can make zero or more bookings | Each booking belongs to exactly one user |
| `bookings.event_id` | One event can receive zero or more bookings | Each booking is for exactly one event |

Attendance is many-to-many. A user can attend multiple events, and an event can have multiple attendees. The `bookings` table connects them and stores each reservation separately. The organizer relationship uses its own foreign key.

## ERD

[View the public EventHive diagram on DrawSQL](https://drawsql.app/teams/ishak-qureshee/diagrams/eventhive)

DrawSQL displays the auto-generated integer IDs as `serial`. The runnable schema declares them as `GENERATED ALWAYS AS IDENTITY`.

```mermaid
erDiagram
    USERS ||--o{ EVENTS : organizes
    USERS ||--o{ BOOKINGS : makes
    EVENTS ||--o{ BOOKINGS : receives

    USERS {
        integer id PK
        text name
        text email UK
        text password
        text role
        timestamptz created_at
        timestamptz updated_at
    }
    EVENTS {
        integer id PK
        text title
        text description
        text category
        timestamptz date
        text location
        integer total_seats
        integer available_seats
        numeric(12,2) price
        integer organizer_id FK
        timestamptz created_at
        timestamptz updated_at
    }
    BOOKINGS {
        integer id PK
        integer event_id FK
        integer attendee_id FK
        integer tickets_booked
        numeric(22,2) total_price
        text status
        timestamptz created_at
        timestamptz updated_at
    }
```

## SQL report explanations

1. **Booking history.** Two `INNER JOIN` clauses connect each booking to its user and event. The report uses the stored total, includes both statuses, and sorts by booking ID.
2. **Events with no booking history.** A correlated `NOT EXISTS` subquery looks for any booking for each event. Even a cancelled booking counts as history. The report sorts by event ID.
3. **Available tech events.** `WHERE` combines three conditions with `AND`. The event must be in the `tech` category, have at least one seat, and start on or after 1 February 2027 at 09:00 in Dhaka. The report sorts by start time and then event ID.
4. **Ticket sales and revenue.** `WHERE` keeps confirmed bookings before grouping by event ID and title. `HAVING COUNT(*) > 2` keeps events with at least three confirmed booking records. Separate `SUM` expressions total tickets and stored booking prices. The report sorts by revenue descending, with event ID ascending for ties.

## Run the reports

In a new PostgreSQL database, run the schema, optional sample data, and reports in order.

```sh
createdb eventhive
psql -X -v ON_ERROR_STOP=1 -d eventhive -f schema.sql -f sample-data.sql -f queries.sql
```

The [assignment sample results](https://github.com/Apollo-Level2-Web-Dev/B8A3/blob/main/QUERY.md#expected-results) show the expected output. The fixture replays bookings, cancellations, and a price change from that sample.

## Viva video

Recording and public link pending.

## Conclusion

EventHive preserves a complete booking history while keeping available seats and confirmed sales accurate. Its four reports use the same three-table schema for booking history, events with zero bookings, available tech events, and revenue.
