# EventHive

## Project overview

EventHive is a PostgreSQL database for event bookings. It tracks who runs each event, who booked tickets, and how many seats are still available.

## Design considerations

- Events can share a title, and a user can book the same event more than once. IDs distinguish individual events and bookings.
- Both user roles can book. An organizer can book events run by other organizers.
- Booking tickets reduces availability. Cancelling returns those seats and keeps the booking in the history.
- Prices use two decimal places in BDT. Each booking stores its total at the time of purchase, so a later price change leaves the old total intact.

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

`bookings` connects users and events in a many-to-many relationship (M:N). Each booking represents one reservation.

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

1. **Booking history.** `INNER JOIN` adds the user's name and event title to each booking. The report includes cancellations and shows the original total in booking ID order.
2. **Events with no bookings.** `NOT EXISTS` checks for any matching booking. Cloud Basics stays off the list because it has a cancelled booking. Results are sorted by event ID.
3. **Available tech events.** `WHERE` checks the category, seat count, and cutoff of 1 February 2027 at 09:00 in Dhaka. Git Workshop starts at that time and is included. Results are sorted by start time and then event ID.
4. **Ticket sales and revenue.** `WHERE` keeps confirmed bookings. Grouping by event ID keeps the two SQL Bootcamp events separate. `HAVING COUNT(*) > 2` checks the number of bookings. The two sums give tickets sold and revenue. Results are sorted by revenue, highest first, with event ID breaking ties.

See the [assignment’s expected results](https://github.com/Apollo-Level2-Web-Dev/B8A3/blob/main/QUERY.md#expected-results) for all four reports.

## Viva video

Recording and public link pending.

## Conclusion

The same booking records answer two different questions. Every booking counts toward event history, and only confirmed bookings count toward sales.
