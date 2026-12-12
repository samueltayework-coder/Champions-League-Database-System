# Champions League Database System

A web-based UEFA Champions League management system developed using ASP.NET Core MVC and PostgreSQL. The project manages teams, players, coaches, referees, countries, seasons, matches, and related football data through a relational database and an interactive web interface.

## Database Architecture (Database-First · PostgreSQL)

The relational schema is located in [`Database/schema.sql`](Database/schema.sql) with full 2026–27 tournament seed data in [`Database/data.sql`](Database/data.sql):

- **20 Relational Tables** with `Person` → `Player`, `Coach`, `Referee`, `Fan` inheritance.
- **4 PostgreSQL Query Functions:** `getSeasonTeams`, `getTeamPlayers`, `getSeasonMatches`, `getMatchLineup`.
- **4 PostgreSQL Triggers:** `teamUEFACountryTrigger`, `seasonTeamLimitTrigger`, `totalCountryQuotaTrigger`, `seasonQuotaTrigger`.

### Recreate the Database Locally
```bash
createdb -U postgres Champions_league
psql -U postgres -d Champions_league -f Database/schema.sql
psql -U postgres -d Champions_league -f Database/data.sql
```

## Web Application Features

### Fans Portal
- **Overview:** Matchday ticker, featured fixture spotlight, Top 8 Round of 16 table preview, latest results, upcoming fixtures, and top scorers/assisters.
- **Matches & Match Center:** Season/stage filtering, recent results and upcoming fixtures, full lineups, goal timelines, disciplinary cards, and match officials.
- **League Table (`Standings`):** Full 36-club League Phase table with UEFA qualification zones and 5-match form indicators.
- **Teams & Players:** Club profiles, coaching staff, seasonal squads, and player career/match logs.
- **Statistics:** Top scorers, top assisters, and disciplinary cards log.
- **Tickets:** Upcoming match ticketing with Admin-controlled official pricing and fan registration.

### Admin Console
- Session-authenticated back office (`/Admin`).
- Full CRUD management for **Teams & Stadiums**, **Seasons & Country Quotas**, **Players, Squads, Coaches & Referees**, **Matches, Results, Lineups, Goals & Cards**, and **Official Ticket Pricing & Issued Tickets**.

## Tech Stack
- **Database:** PostgreSQL 18 (`Npgsql` — Database-First)
- **Backend:** ASP.NET Core MVC (.NET)
- **Frontend:** Razor Views, Bootstrap 5, custom CSS design system & inline SVG icon sprite

## License
Licensed under the [MIT License](LICENSE).
