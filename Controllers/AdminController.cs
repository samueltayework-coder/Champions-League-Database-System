using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

[AdminAuthorize]
public class AdminController : Controller
{
    private readonly Database _database;
    private readonly TicketPriceService _priceService;
    private readonly IConfiguration _configuration;

    public AdminController(Database database, TicketPriceService priceService, IConfiguration configuration)
    {
        _database = database;
        _priceService = priceService;
        _configuration = configuration;
    }

    [HttpGet]
    public IActionResult Login(string? returnUrl)
    {
        if (HttpContext.Session.GetString(AdminAuthorizeAttribute.SessionKey) == "true")
            return RedirectToAction(nameof(Index));

        ViewBag.ReturnUrl = returnUrl;
        return View();
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public IActionResult Login(string username, string password, string? returnUrl)
    {
        var expectedUser = _configuration["AdminAuth:Username"] ?? "admin";
        var expectedPass = _configuration["AdminAuth:Password"] ?? "admin123";

        if (string.Equals(username?.Trim(), expectedUser, StringComparison.OrdinalIgnoreCase) && password == expectedPass)
        {
            HttpContext.Session.SetString(AdminAuthorizeAttribute.SessionKey, "true");
            TempData["Success"] = "Signed in to Admin Console.";
            if (!string.IsNullOrWhiteSpace(returnUrl) && Url.IsLocalUrl(returnUrl))
                return Redirect(returnUrl);
            return RedirectToAction(nameof(Index));
        }

        TempData["Error"] = "Invalid admin username or password.";
        ViewBag.ReturnUrl = returnUrl;
        return View();
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public IActionResult Logout()
    {
        HttpContext.Session.Remove(AdminAuthorizeAttribute.SessionKey);
        TempData["Success"] = "Signed out of Admin Console.";
        return RedirectToAction("Index", "Home");
    }

    [AdminAuthorize]
    public async Task<IActionResult> Index()
    {
        var model = new AdminDashboardViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string countsSql = """
            SELECT
                (SELECT COUNT(*) FROM "Season"),
                (SELECT COUNT(*) FROM "Team"),
                (SELECT COUNT(*) FROM "Player"),
                (SELECT COUNT(*) FROM "Coach"),
                (SELECT COUNT(*) FROM "Referee"),
                (SELECT COUNT(*) FROM "Fan"),
                (SELECT COUNT(*) FROM "Match"),
                (SELECT COUNT(*) FROM "Goal"),
                (SELECT COUNT(*) FROM "Card"),
                (SELECT COUNT(*) FROM "Ticket"),
                (SELECT COUNT(*) FROM "Stage");
            """;

        await using (var cmd = new NpgsqlCommand(countsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            if (await r.ReadAsync())
            {
                model.SeasonsCount = Convert.ToInt32(r.GetInt64(0));
                model.TeamsCount = Convert.ToInt32(r.GetInt64(1));
                model.PlayersCount = Convert.ToInt32(r.GetInt64(2));
                model.CoachesCount = Convert.ToInt32(r.GetInt64(3));
                model.RefereesCount = Convert.ToInt32(r.GetInt64(4));
                model.FansCount = Convert.ToInt32(r.GetInt64(5));
                model.MatchesCount = Convert.ToInt32(r.GetInt64(6));
                model.GoalsCount = Convert.ToInt32(r.GetInt64(7));
                model.CardsCount = Convert.ToInt32(r.GetInt64(8));
                model.TicketsCount = Convert.ToInt32(r.GetInt64(9));
                model.StagesCount = Convert.ToInt32(r.GetInt64(10));
            }
        }

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized",
                   (SELECT COUNT(*) FROM "SeasonTeam" ST WHERE ST."season_no" = S."season_no") AS team_count,
                   (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no") AS match_count,
                   (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no" AND M."is_played" = TRUE) AS played_count
            FROM "Season" S
            ORDER BY
                (SELECT COUNT(*) FROM "SeasonTeam" ST WHERE ST."season_no" = S."season_no") DESC,
                S."is_finalized" DESC,
                S."season_name" DESC
            LIMIT 6;
            """;
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Seasons.Add(new SeasonViewModel
                {
                    SeasonNo = r.GetInt32(0),
                    SeasonName = r.GetString(1),
                    IsFinalized = r.GetBoolean(2),
                    TeamCount = Convert.ToInt32(r.GetInt64(3)),
                    MatchCount = Convert.ToInt32(r.GetInt64(4)),
                    PlayedMatchCount = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        const string matchesSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."home_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."away_team_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            ORDER BY M."is_played" ASC, M."match_datetime" DESC
            LIMIT 6;
            """;
        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.RecentMatches.Add(new MatchSummaryItem
                {
                    MatchNo = r.GetInt32(0),
                    SeasonNo = r.GetInt32(1),
                    SeasonName = r.GetString(2),
                    StageNo = r.GetInt32(3),
                    StageName = r.GetString(4),
                    HomeTeamNo = r.GetInt32(5),
                    HomeTeamName = r.GetString(6),
                    AwayTeamNo = r.GetInt32(7),
                    AwayTeamName = r.GetString(8),
                    StadiumNo = r.GetInt32(9),
                    StadiumName = r.GetString(10),
                    StadiumCapacity = r.GetInt32(11),
                    MatchDatetime = r.GetDateTime(12),
                    IsPlayed = r.GetBoolean(13),
                    HomeGoals = Convert.ToInt32(r.GetInt64(14)),
                    AwayGoals = Convert.ToInt32(r.GetInt64(15))
                });
            }
        }

        const string ticketsSql = """
            SELECT TK."ticket_no", TK."match_no",
                   HT."team_name" || ' vs ' || AT."team_name",
                   STD."stadium_name", M."match_datetime",
                   PE."first_name" || ' ' || PE."last_name",
                   TK."seat_number", TK."price"
            FROM "Ticket" TK
            JOIN "Match" M ON M."match_no" = TK."match_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            JOIN "Person" PE ON PE."person_no" = TK."fan_no"
            ORDER BY TK."ticket_no" DESC
            LIMIT 5;
            """;
        await using (var cmd = new NpgsqlCommand(ticketsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.RecentTickets.Add(new TicketItemViewModel
                {
                    TicketNo = r.GetInt32(0),
                    MatchNo = r.GetInt32(1),
                    MatchLabel = r.GetString(2),
                    StadiumName = r.GetString(3),
                    MatchDatetime = r.GetDateTime(4),
                    FanName = r.GetString(5),
                    SeatNumber = r.GetString(6),
                    Price = r.GetDecimal(7)
                });
            }
        }

        return View(model);
    }

    [AdminAuthorize]
    public async Task<IActionResult> Search(string? q, string? category)
    {
        var trimmed = (q ?? string.Empty).Trim();
        var cat = string.IsNullOrWhiteSpace(category) ? "all" : category.Trim().ToLowerInvariant();

        var model = new AdminSearchViewModel
        {
            Query = trimmed,
            Category = cat
        };

        if (string.IsNullOrEmpty(trimmed))
            return View(model);

        var pattern = $"%{trimmed}%";

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        if (cat is "all" or "teams")
        {
            const string teamsSql = """
                SELECT T."team_no", T."team_name", T."stadium_no", S."stadium_name", S."capacity",
                       T."country_no", C."Country_name", C."is_uefa_member"
                FROM "Team" T
                JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
                JOIN "Country" C ON C."Country_no" = T."country_no"
                WHERE T."team_name" ILIKE @q
                   OR C."Country_name" ILIKE @q
                   OR S."stadium_name" ILIKE @q
                ORDER BY T."team_name"
                LIMIT 50;
                """;
            await using var cmd = new NpgsqlCommand(teamsSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Teams.Add(new Team
                {
                    TeamNo = r.GetInt32(0),
                    TeamName = r.GetString(1),
                    StadiumNo = r.GetInt32(2),
                    StadiumName = r.GetString(3),
                    StadiumCapacity = r.GetInt32(4),
                    CountryNo = r.GetInt32(5),
                    CountryName = r.GetString(6),
                    IsUefaMember = r.GetBoolean(7)
                });
            }
        }

        if (cat is "all" or "players")
        {
            const string playersSql = """
                SELECT PE."person_no", PE."first_name", PE."last_name", PE."nationality_no", C."Country_name",
                       P."position_no", POS."position_name", P."height_cm",
                       (SELECT T."team_name"
                        FROM "SeasonPlayer" SP
                        JOIN "Team" T ON T."team_no" = SP."team_no"
                        WHERE SP."person_no" = P."person_no"
                        ORDER BY SP."season_no" DESC
                        LIMIT 1) AS club_name
                FROM "Player" P
                JOIN "Person" PE ON PE."person_no" = P."person_no"
                JOIN "Position" POS ON POS."position_no" = P."position_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                WHERE (PE."first_name" || ' ' || PE."last_name") ILIKE @q
                   OR C."Country_name" ILIKE @q
                   OR POS."position_name" ILIKE @q
                   OR EXISTS (
                       SELECT 1 FROM "SeasonPlayer" SP
                       JOIN "Team" T ON T."team_no" = SP."team_no"
                       WHERE SP."person_no" = P."person_no" AND T."team_name" ILIKE @q
                   )
                ORDER BY PE."last_name", PE."first_name"
                LIMIT 60;
                """;
            await using var cmd = new NpgsqlCommand(playersSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Players.Add(new PlayerListItem
                {
                    PersonNo = r.GetInt32(0),
                    FirstName = r.GetString(1),
                    LastName = r.GetString(2),
                    NationalityNo = r.GetInt32(3),
                    Nationality = r.GetString(4),
                    PositionNo = r.GetInt32(5),
                    PositionName = r.GetString(6),
                    HeightCm = r.GetInt16(7),
                    CurrentTeamName = r.IsDBNull(8) ? null : r.GetString(8)
                });
            }
        }

        if (cat is "all" or "coaches")
        {
            const string coachesSql = """
                SELECT CO."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name",
                       CO."team_no", T."team_name", CO."coach_role", CO."license_level"
                FROM "Coach" CO
                JOIN "Person" PE ON PE."person_no" = CO."person_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                JOIN "Team" T ON T."team_no" = CO."team_no"
                WHERE (PE."first_name" || ' ' || PE."last_name") ILIKE @q
                   OR T."team_name" ILIKE @q
                   OR C."Country_name" ILIKE @q
                   OR CO."coach_role" ILIKE @q
                   OR CO."license_level" ILIKE @q
                ORDER BY T."team_name", PE."last_name"
                LIMIT 50;
                """;
            await using var cmd = new NpgsqlCommand(coachesSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Coaches.Add(new CoachAdminRow
                {
                    PersonNo = r.GetInt32(0),
                    FullName = r.GetString(1),
                    Nationality = r.GetString(2),
                    TeamNo = r.GetInt32(3),
                    TeamName = r.GetString(4),
                    CoachRole = r.GetString(5),
                    LicenseLevel = r.GetString(6)
                });
            }
        }

        if (cat is "all" or "referees")
        {
            const string refSql = """
                SELECT RF."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name",
                       RF."referee_category", RF."fifa_since_year",
                       (SELECT COUNT(*) FROM "MatchReferee" MR WHERE MR."person_no" = RF."person_no")
                FROM "Referee" RF
                JOIN "Person" PE ON PE."person_no" = RF."person_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                WHERE (PE."first_name" || ' ' || PE."last_name") ILIKE @q
                   OR C."Country_name" ILIKE @q
                   OR RF."referee_category" ILIKE @q
                ORDER BY PE."last_name", PE."first_name"
                LIMIT 50;
                """;
            await using var cmd = new NpgsqlCommand(refSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Referees.Add(new RefereeAdminRow
                {
                    PersonNo = r.GetInt32(0),
                    FullName = r.GetString(1),
                    Nationality = r.GetString(2),
                    RefereeCategory = r.GetString(3),
                    FifaSinceYear = r.IsDBNull(4) ? null : r.GetInt16(4),
                    MatchesOfficiated = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        if (cat is "all" or "fans")
        {
            const string fansSql = """
                SELECT F."person_no", PE."first_name", PE."last_name", F."email", C."Country_name",
                       (SELECT COUNT(*) FROM "Ticket" TK WHERE TK."fan_no" = F."person_no")
                FROM "Fan" F
                JOIN "Person" PE ON PE."person_no" = F."person_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                WHERE (PE."first_name" || ' ' || PE."last_name") ILIKE @q
                   OR F."email" ILIKE @q
                   OR C."Country_name" ILIKE @q
                ORDER BY PE."last_name", PE."first_name"
                LIMIT 50;
                """;
            await using var cmd = new NpgsqlCommand(fansSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Fans.Add(new FanAccountInfo
                {
                    PersonNo = r.GetInt32(0),
                    FirstName = r.GetString(1),
                    LastName = r.GetString(2),
                    Email = r.GetString(3),
                    Nationality = r.GetString(4),
                    TicketCount = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        if (cat is "all" or "stadiums")
        {
            const string stadiumsSql = """
                SELECT S."stadium_no", S."stadium_name", S."capacity", S."country_no", C."Country_name"
                FROM "Stadium" S
                JOIN "Country" C ON C."Country_no" = S."country_no"
                WHERE S."stadium_name" ILIKE @q
                   OR C."Country_name" ILIKE @q
                ORDER BY S."stadium_name"
                LIMIT 50;
                """;
            await using var cmd = new NpgsqlCommand(stadiumsSql, connection);
            cmd.Parameters.AddWithValue("q", pattern);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Stadiums.Add(new StadiumAdminItem
                {
                    StadiumNo = r.GetInt32(0),
                    StadiumName = r.GetString(1),
                    Capacity = r.GetInt32(2),
                    CountryNo = r.GetInt32(3),
                    CountryName = r.GetString(4)
                });
            }
        }

        return View(model);
    }

    [AdminAuthorize]
    public async Task<IActionResult> Teams(int? seasonNo)
    {
        var model = new AdminTeamsViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized"
            FROM "Season" S
            ORDER BY
                (SELECT COUNT(*) FROM "SeasonTeam" ST WHERE ST."season_no" = S."season_no") DESC,
                S."season_name" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Seasons.Add(new SeasonOption
                {
                    SeasonNo = r.GetInt32(0),
                    SeasonName = r.GetString(1),
                    IsFinalized = r.GetBoolean(2)
                });
            }
        }

        if (seasonNo.HasValue)
        {
            if (seasonNo.Value == 0)
            {
                model.SelectedSeasonNo = 0;
                model.SelectedSeasonName = "All Registered Clubs";

                const string allTeamsSql = """
                    SELECT T."team_no", T."team_name", T."stadium_no", S."stadium_name", S."capacity",
                           T."country_no", C."Country_name", C."is_uefa_member"
                    FROM "Team" T
                    JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
                    JOIN "Country" C ON C."Country_no" = T."country_no"
                    ORDER BY T."team_name";
                    """;
                await using var cmd = new NpgsqlCommand(allTeamsSql, connection);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Teams.Add(new Team
                    {
                        TeamNo = r.GetInt32(0),
                        TeamName = r.GetString(1),
                        StadiumNo = r.GetInt32(2),
                        StadiumName = r.GetString(3),
                        StadiumCapacity = r.GetInt32(4),
                        CountryNo = r.GetInt32(5),
                        CountryName = r.GetString(6),
                        IsUefaMember = r.GetBoolean(7)
                    });
                }
            }
            else if (model.Seasons.Any(s => s.SeasonNo == seasonNo.Value))
            {
                model.SelectedSeasonNo = seasonNo.Value;
                model.SelectedSeasonName = model.Seasons.First(s => s.SeasonNo == seasonNo.Value).SeasonName;

                const string seasonTeamsSql = """
                    SELECT T."team_no", T."team_name", T."stadium_no", S."stadium_name", S."capacity",
                           T."country_no", C."Country_name", C."is_uefa_member"
                    FROM "SeasonTeam" ST
                    JOIN "Team" T ON T."team_no" = ST."team_no"
                    JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
                    JOIN "Country" C ON C."Country_no" = T."country_no"
                    WHERE ST."season_no" = @s
                    ORDER BY T."team_name";
                    """;
                await using var cmd = new NpgsqlCommand(seasonTeamsSql, connection);
                cmd.Parameters.AddWithValue("s", seasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Teams.Add(new Team
                    {
                        TeamNo = r.GetInt32(0),
                        TeamName = r.GetString(1),
                        StadiumNo = r.GetInt32(2),
                        StadiumName = r.GetString(3),
                        StadiumCapacity = r.GetInt32(4),
                        CountryNo = r.GetInt32(5),
                        CountryName = r.GetString(6),
                        IsUefaMember = r.GetBoolean(7)
                    });
                }
            }
        }

        const string stadiumsSql = """
            SELECT S."stadium_no", S."stadium_name", S."capacity", S."country_no", C."Country_name"
            FROM "Stadium" S
            JOIN "Country" C ON C."Country_no" = S."country_no"
            ORDER BY S."stadium_name";
            """;
        await using (var cmd = new NpgsqlCommand(stadiumsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Stadiums.Add(new StadiumAdminItem
                {
                    StadiumNo = r.GetInt32(0),
                    StadiumName = r.GetString(1),
                    Capacity = r.GetInt32(2),
                    CountryNo = r.GetInt32(3),
                    CountryName = r.GetString(4)
                });
            }
        }

        const string countriesSql = """
            SELECT "Country_no", "Country_name", "is_uefa_member"
            FROM "Country"
            ORDER BY "is_uefa_member" DESC, "Country_name";
            """;
        await using (var cmd = new NpgsqlCommand(countriesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Countries.Add(new LookupOption
                {
                    Id = r.GetInt32(0),
                    Name = r.GetString(1),
                    Flag = r.GetBoolean(2)
                });
            }
        }

        return View(model);
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddTeam(string teamName, int stadiumNo, int countryNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                INSERT INTO "Team" ("team_name", "stadium_no", "country_no")
                VALUES (@name, @stadium, @country);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("name", teamName.Trim());
            cmd.Parameters.AddWithValue("stadium", stadiumNo);
            cmd.Parameters.AddWithValue("country", countryNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Team '{teamName}' added successfully.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Teams));
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UpdateTeam(int teamNo, string teamName, int stadiumNo, int countryNo, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                UPDATE "Team"
                SET "team_name" = @name, "stadium_no" = @stadium, "country_no" = @country
                WHERE "team_no" = @id;
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("id", teamNo);
            cmd.Parameters.AddWithValue("name", teamName.Trim());
            cmd.Parameters.AddWithValue("stadium", stadiumNo);
            cmd.Parameters.AddWithValue("country", countryNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Team '{teamName}' updated successfully.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Teams), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteTeam(int teamNo, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "Team" WHERE "team_no" = @id;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("id", teamNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Team #{teamNo} removed successfully.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Teams), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddStadium(string stadiumName, int capacity, int countryNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                INSERT INTO "Stadium" ("stadium_name", "capacity", "country_no")
                VALUES (@name, @cap, @country);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("name", stadiumName.Trim());
            cmd.Parameters.AddWithValue("cap", capacity);
            cmd.Parameters.AddWithValue("country", countryNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Stadium '{stadiumName}' added.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Teams));
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteStadium(int stadiumNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "Stadium" WHERE "stadium_no" = @id;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("id", stadiumNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Stadium #{stadiumNo} removed.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Teams));
    }

    [AdminAuthorize]
    public async Task<IActionResult> TeamSquad(int id, int? seasonNo)
    {
        var model = new AdminTeamSquadViewModel { TeamNo = id };

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string teamSql = """
            SELECT T."team_name", C."Country_name", S."stadium_name"
            FROM "Team" T
            JOIN "Country" C ON C."Country_no" = T."country_no"
            JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
            WHERE T."team_no" = @id;
            """;
        await using (var cmd = new NpgsqlCommand(teamSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            if (!await r.ReadAsync()) return NotFound();
            model.TeamName = r.GetString(0);
            model.CountryName = r.GetString(1);
            model.StadiumName = r.GetString(2);
        }

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized"
            FROM "SeasonTeam" ST
            JOIN "Season" S ON S."season_no" = ST."season_no"
            WHERE ST."team_no" = @t
            ORDER BY S."season_no" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        {
            cmd.Parameters.AddWithValue("t", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Seasons.Add(new SeasonOption
                {
                    SeasonNo = r.GetInt32(0),
                    SeasonName = r.GetString(1),
                    IsFinalized = r.GetBoolean(2)
                });
            }
        }

        if (model.Seasons.Count > 0)
        {
            var selected = model.Seasons.FirstOrDefault(s => s.SeasonNo == seasonNo) ?? model.Seasons[0];
            model.SelectedSeasonNo = selected.SeasonNo;

            const string squadSql = """
                SELECT
                    TP."person_no", PE."first_name", PE."last_name", C."Country_name",
                    POS."position_name", TP."shirt_number", TP."height_cm", PE."date_of_birth"
                FROM public."getTeamPlayers"(@s, @t) TP
                JOIN "Person" PE ON PE."person_no" = TP."person_no"
                JOIN "Position" POS ON POS."position_no" = TP."position_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                ORDER BY TP."shirt_number";
                """;
            await using (var cmd = new NpgsqlCommand(squadSql, connection))
            {
                cmd.Parameters.AddWithValue("s", selected.SeasonNo);
                cmd.Parameters.AddWithValue("t", id);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Players.Add(new SquadPlayer
                    {
                        PersonNo = r.GetInt32(0),
                        FirstName = r.GetString(1),
                        LastName = r.GetString(2),
                        Nationality = r.GetString(3),
                        PositionName = r.GetString(4),
                        ShirtNumber = r.GetInt16(5),
                        HeightCm = r.IsDBNull(6) ? null : r.GetInt16(6),
                        DateOfBirth = r.IsDBNull(7) ? null : r.GetDateTime(7)
                    });
                }
            }

            const string availSql = """
                SELECT PE."person_no", PE."first_name", PE."last_name", POS."position_name"
                FROM "Player" P
                JOIN "Person" PE ON PE."person_no" = P."person_no"
                JOIN "Position" POS ON POS."position_no" = P."position_no"
                WHERE NOT EXISTS (
                    SELECT 1 FROM "SeasonPlayer" SP
                    WHERE SP."season_no" = @s AND SP."person_no" = P."person_no"
                )
                ORDER BY PE."last_name", PE."first_name";
                """;
            await using (var cmd = new NpgsqlCommand(availSql, connection))
            {
                cmd.Parameters.AddWithValue("s", selected.SeasonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.AvailablePlayers.Add(new PlayerListItem
                    {
                        PersonNo = r.GetInt32(0),
                        FirstName = r.GetString(1),
                        LastName = r.GetString(2),
                        PositionName = r.GetString(3)
                    });
                }
            }
        }

        await using (var cmd = new NpgsqlCommand("""SELECT "Country_no", "Country_name" FROM "Country" ORDER BY "Country_name";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });

        await using (var cmd = new NpgsqlCommand("""SELECT "position_no", "position_name" FROM "Position" ORDER BY "position_no";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Positions.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CreateAndAddPlayerToTeamSquad(
        int teamNo,
        int seasonNo,
        string firstName,
        string lastName,
        DateTime? dateOfBirth,
        int nationalityNo,
        int positionNo,
        short heightCm,
        short shirtNumber)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string pSql = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Player', @nat)
                RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(pSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string plSql = """INSERT INTO "Player" ("person_no", "position_no", "height_cm") VALUES (@pno, @pos, @h);""";
            await using (var cmd = new NpgsqlCommand(plSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("pos", positionNo);
                cmd.Parameters.AddWithValue("h", heightCm);
                await cmd.ExecuteNonQueryAsync();
            }

            const string spSql = """INSERT INTO "SeasonPlayer" ("season_no", "team_no", "person_no", "shirt_number") VALUES (@s, @t, @p, @num);""";
            await using (var cmd = new NpgsqlCommand(spSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("s", seasonNo);
                cmd.Parameters.AddWithValue("t", teamNo);
                cmd.Parameters.AddWithValue("p", personNo);
                cmd.Parameters.AddWithValue("num", shirtNumber);
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"{firstName} {lastName} (#{shirtNumber}) created and added to squad.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(TeamSquad), new { id = teamNo, seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddPlayerToTeamSquad(int teamNo, int seasonNo, int personNo, short shirtNumber)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            const string sql = """
                INSERT INTO "SeasonPlayer" ("season_no", "team_no", "person_no", "shirt_number")
                VALUES (@s, @t, @p, @num);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            cmd.Parameters.AddWithValue("p", personNo);
            cmd.Parameters.AddWithValue("num", shirtNumber);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Player assigned to squad with shirt #{shirtNumber}.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(TeamSquad), new { id = teamNo, seasonNo });
    }

    [HttpPost]
    [AdminAuthorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RemovePlayerFromTeamSquad(int teamNo, int seasonNo, int personNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            const string sql = """
                DELETE FROM "SeasonPlayer"
                WHERE "season_no" = @s AND "team_no" = @t AND "person_no" = @p;
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            cmd.Parameters.AddWithValue("p", personNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Player removed from squad.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(TeamSquad), new { id = teamNo, seasonNo });
    }

    public async Task<IActionResult> Seasons(int? seasonNo)
    {
        var model = new AdminSeasonsViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized",
                   (SELECT COUNT(*) FROM "SeasonTeam" ST WHERE ST."season_no" = S."season_no"),
                   (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no"),
                   (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no" AND M."is_played" = TRUE)
            FROM "Season" S
            ORDER BY S."season_no" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Seasons.Add(new SeasonViewModel
                {
                    SeasonNo = r.GetInt32(0),
                    SeasonName = r.GetString(1),
                    IsFinalized = r.GetBoolean(2),
                    TeamCount = Convert.ToInt32(r.GetInt64(3)),
                    MatchCount = Convert.ToInt32(r.GetInt64(4)),
                    PlayedMatchCount = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        const string countriesSql = """
            SELECT "Country_no", "Country_name", "is_uefa_member"
            FROM "Country"
            WHERE "is_uefa_member" = TRUE
            ORDER BY "Country_name";
            """;
        await using (var cmd = new NpgsqlCommand(countriesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1), Flag = r.GetBoolean(2) });
        }

        const string stadiumsSql = """
            SELECT S."stadium_no", S."stadium_name", S."capacity", S."country_no", C."Country_name"
            FROM "Stadium" S
            JOIN "Country" C ON C."Country_no" = S."country_no"
            ORDER BY S."stadium_name";
            """;
        await using (var cmd = new NpgsqlCommand(stadiumsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Stadiums.Add(new StadiumAdminItem
                {
                    StadiumNo = r.GetInt32(0),
                    StadiumName = r.GetString(1),
                    Capacity = r.GetInt32(2),
                    CountryNo = r.GetInt32(3),
                    CountryName = r.GetString(4)
                });
            }
        }

        const string stagesSql = """SELECT "stage_no", "stage_name" FROM "Stage" ORDER BY "stage_no";""";
        await using (var cmd = new NpgsqlCommand(stagesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Stages.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });
        }

        var selected = seasonNo.HasValue
            ? model.Seasons.FirstOrDefault(s => s.SeasonNo == seasonNo.Value)
            : (model.Seasons.FirstOrDefault(s => s.TeamCount > 0) ?? model.Seasons.FirstOrDefault());

        if (selected != null)
        {
            model.SelectedSeasonNo = selected.SeasonNo;
            model.SelectedSeason = selected;

            const string regTeamsSql = """
                SELECT GT."team_no", GT."team_name", C."Country_name", STD."stadium_name"
                FROM public."getSeasonTeams"(@s) GT
                JOIN "Team" T ON T."team_no" = GT."team_no"
                JOIN "Country" C ON C."Country_no" = T."country_no"
                JOIN "Stadium" STD ON STD."stadium_no" = T."stadium_no"
                ORDER BY GT."team_name";
                """;
            await using (var cmd = new NpgsqlCommand(regTeamsSql, connection))
            {
                cmd.Parameters.AddWithValue("s", selected.SeasonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.RegisteredTeams.Add(new SeasonTeamViewModel
                    {
                        TeamNo = r.GetInt32(0),
                        TeamName = r.GetString(1),
                        CountryName = r.GetString(2),
                        StadiumName = r.GetString(3)
                    });
                }
            }

            const string availSql = """
                SELECT T."team_no", T."team_name", C."Country_name"
                FROM "Team" T
                JOIN "Country" C ON C."Country_no" = T."country_no"
                WHERE NOT EXISTS (
                    SELECT 1 FROM "SeasonTeam" ST WHERE ST."season_no" = @s AND ST."team_no" = T."team_no"
                )
                ORDER BY T."team_name";
                """;
            await using (var cmd = new NpgsqlCommand(availSql, connection))
            {
                cmd.Parameters.AddWithValue("s", selected.SeasonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.AvailableTeams.Add(new Team
                    {
                        TeamNo = r.GetInt32(0),
                        TeamName = r.GetString(1),
                        CountryName = r.GetString(2)
                    });
                }
            }

            const string quotasSql = """
                SELECT
                    C."Country_no",
                    C."Country_name",
                    COUNT(ST."team_no") AS country_quota
                FROM "SeasonTeam" ST
                JOIN "Team" T
                    ON T."team_no" = ST."team_no"
                JOIN "Country" C
                    ON C."Country_no" = T."country_no"
                WHERE ST."season_no" = @s
                GROUP BY C."Country_no", C."Country_name"
                ORDER BY country_quota DESC, C."Country_name";
                """;
            await using (var cmd = new NpgsqlCommand(quotasSql, connection))
            {
                cmd.Parameters.AddWithValue("s", selected.SeasonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    var quotaCount = Convert.ToInt32(r.GetInt64(2));
                    var item = new CountryQuotaStatusItem
                    {
                        CountryNo = r.GetInt32(0),
                        CountryName = r.GetString(1),
                        RequiredQuota = (short)quotaCount,
                        RegisteredTeams = quotaCount
                    };
                    model.CountryQuotas.Add(item);
                    model.TotalQuotaSum += quotaCount;
                }
            }
        }

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CreateSeason(string seasonName)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """INSERT INTO "Season" ("season_name", "is_finalized") VALUES (@name, FALSE) RETURNING "season_no";""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("name", seasonName.Trim());
            var newId = Convert.ToInt32(await cmd.ExecuteScalarAsync());

            TempData["Success"] = $"Season '{seasonName}' created.";
            return RedirectToAction(nameof(Seasons), new { seasonNo = newId });
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
            return RedirectToAction(nameof(Seasons));
        }
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> ToggleFinalizeSeason(int seasonNo, bool finalize)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """UPDATE "Season" SET "is_finalized" = @val WHERE "season_no" = @id;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("val", finalize);
            cmd.Parameters.AddWithValue("id", seasonNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = finalize
                ? "Season finalized and locked. Unlock the season first to make any changes."
                : "Season unlocked. You can now modify clubs, squads, and matches.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Seasons), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddTeamToSeason(int seasonNo, int teamNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """INSERT INTO "SeasonTeam" ("season_no", "team_no") VALUES (@s, @t);""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Team registered in season.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Seasons), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CreateTeamAndAddToSeason(
        int seasonNo,
        string teamName,
        int countryNo,
        int? existingStadiumNo,
        string? newStadiumName,
        int? newStadiumCapacity)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int stadiumNo;
            if (existingStadiumNo.HasValue && existingStadiumNo.Value > 0)
            {
                stadiumNo = existingStadiumNo.Value;
            }
            else
            {
                if (string.IsNullOrWhiteSpace(newStadiumName))
                {
                    TempData["Error"] = "Please select an existing stadium or enter a new stadium name.";
                    return RedirectToAction(nameof(Seasons), new { seasonNo });
                }

                const string insStadium = """
                    INSERT INTO "Stadium" ("stadium_name", "capacity", "country_no")
                    VALUES (@sn, @cap, @c)
                    RETURNING "stadium_no";
                    """;
                await using var sCmd = new NpgsqlCommand(insStadium, connection, tx);
                sCmd.Parameters.AddWithValue("sn", newStadiumName.Trim());
                sCmd.Parameters.AddWithValue("cap", newStadiumCapacity ?? 30000);
                sCmd.Parameters.AddWithValue("c", countryNo);
                stadiumNo = Convert.ToInt32(await sCmd.ExecuteScalarAsync());
            }

            int teamNo;
            const string insTeam = """
                INSERT INTO "Team" ("team_name", "stadium_no", "country_no")
                VALUES (@tn, @std, @c)
                RETURNING "team_no";
                """;
            await using (var tCmd = new NpgsqlCommand(insTeam, connection, tx))
            {
                tCmd.Parameters.AddWithValue("tn", teamName.Trim());
                tCmd.Parameters.AddWithValue("std", stadiumNo);
                tCmd.Parameters.AddWithValue("c", countryNo);
                teamNo = Convert.ToInt32(await tCmd.ExecuteScalarAsync());
            }

            const string insSeasonTeam = """INSERT INTO "SeasonTeam" ("season_no", "team_no") VALUES (@s, @t);""";
            await using (var stCmd = new NpgsqlCommand(insSeasonTeam, connection, tx))
            {
                stCmd.Parameters.AddWithValue("s", seasonNo);
                stCmd.Parameters.AddWithValue("t", teamNo);
                await stCmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"New club '{teamName.Trim()}' created and registered in the season.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Seasons), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RemoveTeamFromSeason(int seasonNo, int teamNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "SeasonTeam" WHERE "season_no" = @s AND "team_no" = @t;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Team removed from season.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Seasons), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SeedStages(int? seasonNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            string[] stages = ["Qualifying Round", "League Phase", "Knockout", "Final"];
            foreach (var st in stages)
            {
                const string sql = """INSERT INTO "Stage" ("stage_name") VALUES (@name) ON CONFLICT ("stage_name") DO NOTHING;""";
                await using var cmd = new NpgsqlCommand(sql, connection);
                cmd.Parameters.AddWithValue("name", st);
                await cmd.ExecuteNonQueryAsync();
            }
            TempData["Success"] = "All 4 official UEFA stages ensured (Qualifying Round, League Phase, Knockout, Final).";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Seasons), new { seasonNo });
    }

    public async Task<IActionResult> People(int? seasonNo)
    {
        var model = new AdminPeopleViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        await using (var cmd = new NpgsqlCommand("""SELECT "season_no", "season_name", "is_finalized" FROM "Season" ORDER BY "season_no" DESC;""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Seasons.Add(new SeasonOption { SeasonNo = r.GetInt32(0), SeasonName = r.GetString(1), IsFinalized = r.GetBoolean(2) });

        if (seasonNo.HasValue && model.Seasons.Any(s => s.SeasonNo == seasonNo.Value))
        {
            model.SelectedSeasonNo = seasonNo.Value;
        }
        else if (model.Seasons.Count > 0)
        {
            const string activeSpSeasonSql = """SELECT "season_no" FROM "SeasonTeam" GROUP BY "season_no" ORDER BY "season_no" DESC LIMIT 1;""";
            await using var sCmd = new NpgsqlCommand(activeSpSeasonSql, connection);
            var obj = await sCmd.ExecuteScalarAsync();
            model.SelectedSeasonNo = obj != null ? Convert.ToInt32(obj) : model.Seasons[0].SeasonNo;
        }

        if (model.SelectedSeasonNo.HasValue)
        {
            model.SelectedSeasonName = model.Seasons.FirstOrDefault(s => s.SeasonNo == model.SelectedSeasonNo.Value)?.SeasonName ?? string.Empty;

            const string seasonTeamsSql = """
                SELECT T."team_no", T."team_name", T."stadium_no", S."stadium_name", S."capacity",
                       T."country_no", C."Country_name", C."is_uefa_member"
                FROM "SeasonTeam" ST
                JOIN "Team" T ON T."team_no" = ST."team_no"
                JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
                JOIN "Country" C ON C."Country_no" = T."country_no"
                WHERE ST."season_no" = @s
                ORDER BY T."team_name";
                """;
            await using (var cmd = new NpgsqlCommand(seasonTeamsSql, connection))
            {
                cmd.Parameters.AddWithValue("s", model.SelectedSeasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.SeasonTeams.Add(new Team
                    {
                        TeamNo = r.GetInt32(0),
                        TeamName = r.GetString(1),
                        StadiumNo = r.GetInt32(2),
                        StadiumName = r.GetString(3),
                        StadiumCapacity = r.GetInt32(4),
                        CountryNo = r.GetInt32(5),
                        CountryName = r.GetString(6),
                        IsUefaMember = r.GetBoolean(7)
                    });
                }
            }

            const string seasonPlayersListSql = """
                SELECT PE."person_no", PE."first_name", PE."last_name", PE."nationality_no", C."Country_name",
                       P."position_no", POS."position_name", P."height_cm",
                       SP."team_no", T."team_name"
                FROM "SeasonPlayer" SP
                JOIN "Player" P ON P."person_no" = SP."person_no"
                JOIN "Person" PE ON PE."person_no" = P."person_no"
                JOIN "Position" POS ON POS."position_no" = P."position_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                JOIN "Team" T ON T."team_no" = SP."team_no"
                WHERE SP."season_no" = @s
                ORDER BY PE."last_name", PE."first_name";
                """;
            await using (var cmd = new NpgsqlCommand(seasonPlayersListSql, connection))
            {
                cmd.Parameters.AddWithValue("s", model.SelectedSeasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Players.Add(new PlayerListItem
                    {
                        PersonNo = r.GetInt32(0),
                        FirstName = r.GetString(1),
                        LastName = r.GetString(2),
                        NationalityNo = r.GetInt32(3),
                        Nationality = r.GetString(4),
                        PositionNo = r.GetInt32(5),
                        PositionName = r.GetString(6),
                        HeightCm = r.GetInt16(7),
                        CurrentTeamNo = r.GetInt32(8),
                        CurrentTeamName = r.GetString(9)
                    });
                }
            }

            const string spSql = """
                SELECT SP."season_no", SE."season_name", SP."team_no", T."team_name",
                       SP."person_no", PE."first_name" || ' ' || PE."last_name", POS."position_name", SP."shirt_number"
                FROM "SeasonPlayer" SP
                JOIN "Season" SE ON SE."season_no" = SP."season_no"
                JOIN "Team" T ON T."team_no" = SP."team_no"
                JOIN "Person" PE ON PE."person_no" = SP."person_no"
                JOIN "Player" P ON P."person_no" = SP."person_no"
                JOIN "Position" POS ON POS."position_no" = P."position_no"
                WHERE SP."season_no" = @s
                ORDER BY T."team_name", SP."shirt_number";
                """;
            await using (var cmd = new NpgsqlCommand(spSql, connection))
            {
                cmd.Parameters.AddWithValue("s", model.SelectedSeasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.SeasonPlayers.Add(new SeasonPlayerAdminRow
                    {
                        SeasonNo = r.GetInt32(0),
                        SeasonName = r.GetString(1),
                        TeamNo = r.GetInt32(2),
                        TeamName = r.GetString(3),
                        PersonNo = r.GetInt32(4),
                        PlayerName = r.GetString(5),
                        PositionName = r.GetString(6),
                        ShirtNumber = r.GetInt16(7)
                    });
                }
            }

            const string coachesSql = """
                SELECT CO."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name",
                       CO."team_no", T."team_name", CO."coach_role", CO."license_level"
                FROM "Coach" CO
                JOIN "SeasonTeam" ST ON ST."team_no" = CO."team_no" AND ST."season_no" = @s
                JOIN "Person" PE ON PE."person_no" = CO."person_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                JOIN "Team" T ON T."team_no" = CO."team_no"
                ORDER BY T."team_name", PE."last_name";
                """;
            await using (var cmd = new NpgsqlCommand(coachesSql, connection))
            {
                cmd.Parameters.AddWithValue("s", model.SelectedSeasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Coaches.Add(new CoachAdminRow
                    {
                        PersonNo = r.GetInt32(0),
                        FullName = r.GetString(1),
                        Nationality = r.GetString(2),
                        TeamNo = r.GetInt32(3),
                        TeamName = r.GetString(4),
                        CoachRole = r.GetString(5),
                        LicenseLevel = r.GetString(6)
                    });
                }
            }

            const string refSql = """
                SELECT RF."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name",
                       RF."referee_category", RF."fifa_since_year",
                       COUNT(DISTINCT MR."match_no")
                FROM "Referee" RF
                JOIN "MatchReferee" MR ON MR."person_no" = RF."person_no"
                JOIN "Match" M ON M."match_no" = MR."match_no" AND M."season_no" = @s
                JOIN "Person" PE ON PE."person_no" = RF."person_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                GROUP BY RF."person_no", PE."first_name", PE."last_name", C."Country_name",
                         RF."referee_category", RF."fifa_since_year"
                ORDER BY PE."last_name";
                """;
            await using (var cmd = new NpgsqlCommand(refSql, connection))
            {
                cmd.Parameters.AddWithValue("s", model.SelectedSeasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    model.Referees.Add(new RefereeAdminRow
                    {
                        PersonNo = r.GetInt32(0),
                        FullName = r.GetString(1),
                        Nationality = r.GetString(2),
                        RefereeCategory = r.GetString(3),
                        FifaSinceYear = r.IsDBNull(4) ? null : r.GetInt16(4),
                        MatchesOfficiated = Convert.ToInt32(r.GetInt64(5))
                    });
                }
            }
        }

        const string allPlayersSql = """
            SELECT PE."person_no", PE."first_name", PE."last_name", PE."nationality_no", C."Country_name", P."position_no", POS."position_name", P."height_cm"
            FROM "Player" P
            JOIN "Person" PE ON PE."person_no" = P."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            ORDER BY PE."last_name", PE."first_name";
            """;
        await using (var cmd = new NpgsqlCommand(allPlayersSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.AllPlayers.Add(new PlayerListItem
                {
                    PersonNo = r.GetInt32(0),
                    FirstName = r.GetString(1),
                    LastName = r.GetString(2),
                    NationalityNo = r.GetInt32(3),
                    Nationality = r.GetString(4),
                    PositionNo = r.GetInt32(5),
                    PositionName = r.GetString(6),
                    HeightCm = r.GetInt16(7)
                });
            }
        }

        await using (var cmd = new NpgsqlCommand("""SELECT "Country_no", "Country_name" FROM "Country" ORDER BY "Country_name";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });

        await using (var cmd = new NpgsqlCommand("""SELECT "position_no", "position_name" FROM "Position" ORDER BY "position_no";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Positions.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });

        await using (var cmd = new NpgsqlCommand("""SELECT "team_no", "team_name" FROM "Team" ORDER BY "team_name";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Teams.Add(new Team { TeamNo = r.GetInt32(0), TeamName = r.GetString(1) });

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddPlayer(string firstName, string lastName, DateTime? dateOfBirth, int nationalityNo, int positionNo, short heightCm, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string pSql = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Player', @nat) RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(pSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string plSql = """INSERT INTO "Player" ("person_no", "position_no", "height_cm") VALUES (@pno, @pos, @h);""";
            await using (var cmd = new NpgsqlCommand(plSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("pos", positionNo);
                cmd.Parameters.AddWithValue("h", heightCm);
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Player {firstName} {lastName} created.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UpdatePlayer(int personNo, string firstName, string lastName, int nationalityNo, int positionNo, short heightCm, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            const string pSql = """
                UPDATE "Person"
                SET "first_name" = @fn, "last_name" = @ln, "nationality_no" = @nat
                WHERE "person_no" = @id;
                """;
            await using (var cmd = new NpgsqlCommand(pSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("id", personNo);
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                await cmd.ExecuteNonQueryAsync();
            }

            const string plSql = """
                UPDATE "Player"
                SET "position_no" = @pos, "height_cm" = @h
                WHERE "person_no" = @id;
                """;
            await using (var cmd = new NpgsqlCommand(plSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("id", personNo);
                cmd.Parameters.AddWithValue("pos", positionNo);
                cmd.Parameters.AddWithValue("h", heightCm);
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Player {firstName} {lastName} updated.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AssignSeasonPlayer(int seasonNo, int teamNo, int personNo, short shirtNumber)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                INSERT INTO "SeasonPlayer" ("season_no", "team_no", "person_no", "shirt_number")
                VALUES (@s, @t, @p, @num);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            cmd.Parameters.AddWithValue("p", personNo);
            cmd.Parameters.AddWithValue("num", shirtNumber);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Player assigned to squad with shirt #{shirtNumber}.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RemoveSeasonPlayer(int seasonNo, int teamNo, int personNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "SeasonPlayer" WHERE "season_no" = @s AND "team_no" = @t AND "person_no" = @p;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            cmd.Parameters.AddWithValue("p", personNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Player removed from season squad.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeletePlayer(int personNo, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Player" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Person" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await tx.CommitAsync();
            TempData["Success"] = $"Player #{personNo} deleted.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddCoach(string firstName, string lastName, DateTime? dateOfBirth, int nationalityNo, int teamNo, string coachRole, string licenseLevel, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string pSql = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Coach', @nat) RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(pSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string cSql = """
                INSERT INTO "Coach" ("person_no", "team_no", "coach_role", "license_level")
                VALUES (@pno, @tno, @role, @lic);
                """;
            await using (var cmd = new NpgsqlCommand(cSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("tno", teamNo);
                cmd.Parameters.AddWithValue("role", coachRole.Trim());
                cmd.Parameters.AddWithValue("lic", licenseLevel.Trim());
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Coach {firstName} {lastName} added.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteCoach(int personNo, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Coach" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Person" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await tx.CommitAsync();
            TempData["Success"] = "Coach removed.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddReferee(string firstName, string lastName, DateTime? dateOfBirth, int nationalityNo, string refereeCategory, short? fifaSinceYear, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string pSql = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Referee', @nat) RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(pSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string rSql = """
                INSERT INTO "Referee" ("person_no", "referee_category", "fifa_since_year")
                VALUES (@pno, @cat, @yr);
                """;
            await using (var cmd = new NpgsqlCommand(rSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("cat", refereeCategory.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("yr", NpgsqlTypes.NpgsqlDbType.Smallint) { Value = fifaSinceYear.HasValue ? fifaSinceYear.Value : DBNull.Value });
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Referee {firstName} {lastName} added.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteReferee(int personNo, int? returnSeasonNo = null)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Referee" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await using (var cmd = new NpgsqlCommand("""DELETE FROM "Person" WHERE "person_no" = @p;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", personNo);
                await cmd.ExecuteNonQueryAsync();
            }
            await tx.CommitAsync();
            TempData["Success"] = "Referee removed.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(People), new { seasonNo = returnSeasonNo });
    }

    public async Task<IActionResult> Matches()
    {
        var model = new AdminMatchesViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string matchesSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."home_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."away_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = M."match_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            ORDER BY M."match_datetime" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Matches.Add(new MatchSummaryItem
                {
                    MatchNo = r.GetInt32(0),
                    SeasonNo = r.GetInt32(1),
                    SeasonName = r.GetString(2),
                    StageNo = r.GetInt32(3),
                    StageName = r.GetString(4),
                    HomeTeamNo = r.GetInt32(5),
                    HomeTeamName = r.GetString(6),
                    AwayTeamNo = r.GetInt32(7),
                    AwayTeamName = r.GetString(8),
                    StadiumNo = r.GetInt32(9),
                    StadiumName = r.GetString(10),
                    StadiumCapacity = r.GetInt32(11),
                    MatchDatetime = r.GetDateTime(12),
                    IsPlayed = r.GetBoolean(13),
                    HomeGoals = Convert.ToInt32(r.GetInt64(14)),
                    AwayGoals = Convert.ToInt32(r.GetInt64(15)),
                    TicketsSold = Convert.ToInt32(r.GetInt64(16))
                });
            }
        }

        await using (var cmd = new NpgsqlCommand("""SELECT "season_no", "season_name", "is_finalized" FROM "Season" ORDER BY "season_no" DESC;""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Seasons.Add(new SeasonOption { SeasonNo = r.GetInt32(0), SeasonName = r.GetString(1), IsFinalized = r.GetBoolean(2) });

        await using (var cmd = new NpgsqlCommand("""SELECT "stage_no", "stage_name" FROM "Stage" ORDER BY "stage_no";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Stages.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });

        await using (var cmd = new NpgsqlCommand("""SELECT "team_no", "team_name", "stadium_no" FROM "Team" ORDER BY "team_name";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Teams.Add(new Team { TeamNo = r.GetInt32(0), TeamName = r.GetString(1), StadiumNo = r.GetInt32(2) });

        await using (var cmd = new NpgsqlCommand("""SELECT "stadium_no", "stadium_name", "capacity" FROM "Stadium" ORDER BY "stadium_name";""", connection))
        await using (var r = await cmd.ExecuteReaderAsync())
            while (await r.ReadAsync()) model.Stadiums.Add(new StadiumAdminItem { StadiumNo = r.GetInt32(0), StadiumName = r.GetString(1), Capacity = r.GetInt32(2) });

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CreateMatch(int seasonNo, int stageNo, int homeTeamNo, int awayTeamNo, int? stadiumNo, DateTime matchDatetime, bool isPlayed)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            int resolvedStadiumNo = stadiumNo ?? 0;
            if (resolvedStadiumNo <= 0)
            {
                const string homeStdSql = """SELECT "stadium_no" FROM "Team" WHERE "team_no" = @ht;""";
                await using var stdCmd = new NpgsqlCommand(homeStdSql, connection);
                stdCmd.Parameters.AddWithValue("ht", homeTeamNo);
                var obj = await stdCmd.ExecuteScalarAsync();
                if (obj != null) resolvedStadiumNo = Convert.ToInt32(obj);
            }

            const string sql = """
                INSERT INTO "Match" ("season_no", "stage_no", "home_team_no", "away_team_no", "stadium_no", "match_datetime", "is_played")
                VALUES (@s, @st, @ht, @at, @std, @dt, @played)
                RETURNING "match_no";
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("st", stageNo);
            cmd.Parameters.AddWithValue("ht", homeTeamNo);
            cmd.Parameters.AddWithValue("at", awayTeamNo);
            cmd.Parameters.AddWithValue("std", resolvedStadiumNo);
            cmd.Parameters.AddWithValue("dt", matchDatetime);
            cmd.Parameters.AddWithValue("played", isPlayed);
            var matchNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());

            await EnsureDefaultStartingLineupAsync(connection, matchNo, seasonNo, homeTeamNo, awayTeamNo);

            TempData["Success"] = $"Match #{matchNo} created with default starting lineups loaded! You can now edit lineups, goals, cards, and officials.";
            return RedirectToAction(nameof(MatchManage), new { id = matchNo });
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
            return RedirectToAction(nameof(Matches));
        }
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteMatch(int matchNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "Match" WHERE "match_no" = @id;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("id", matchNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Match #{matchNo} deleted.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Matches));
    }

    public async Task<IActionResult> MatchManage(int id)
    {
        var model = new AdminMatchManageViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string matchSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."home_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."away_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = M."match_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            WHERE M."match_no" = @id;
            """;
        await using (var cmd = new NpgsqlCommand(matchSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            if (!await r.ReadAsync()) return NotFound();

            model.Match = new MatchSummaryItem
            {
                MatchNo = r.GetInt32(0),
                SeasonNo = r.GetInt32(1),
                SeasonName = r.GetString(2),
                StageNo = r.GetInt32(3),
                StageName = r.GetString(4),
                HomeTeamNo = r.GetInt32(5),
                HomeTeamName = r.GetString(6),
                AwayTeamNo = r.GetInt32(7),
                AwayTeamName = r.GetString(8),
                StadiumNo = r.GetInt32(9),
                StadiumName = r.GetString(10),
                StadiumCapacity = r.GetInt32(11),
                MatchDatetime = r.GetDateTime(12),
                IsPlayed = r.GetBoolean(13),
                HomeGoals = Convert.ToInt32(r.GetInt64(14)),
                AwayGoals = Convert.ToInt32(r.GetInt64(15)),
                TicketsSold = Convert.ToInt32(r.GetInt64(16)),
                TicketPrice = _priceService.GetPrice(r.GetInt32(0), r.GetString(4))
            };
        }

        await EnsureDefaultStartingLineupAsync(connection, id, model.Match.SeasonNo, model.Match.HomeTeamNo, model.Match.AwayTeamNo);

        const string lineupSql = """
            SELECT L."person_no", PE."first_name" || ' ' || PE."last_name", POS."position_name",
                   COALESCE(SP."shirt_number", 0::smallint), L."team_no", T."team_name",
                   L."is_starter", L."minutes_played", L."goals", L."assists"
            FROM public."getMatchLineup"(@id) L
            JOIN "Person" PE ON PE."person_no" = L."person_no"
            JOIN "Player" P ON P."person_no" = L."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Team" T ON T."team_no" = L."team_no"
            LEFT JOIN "SeasonPlayer" SP ON SP."season_no" = @s AND SP."team_no" = L."team_no" AND SP."person_no" = L."person_no"
            ORDER BY L."team_no", L."is_starter" DESC, SP."shirt_number";
            """;
        await using (var cmd = new NpgsqlCommand(lineupSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            cmd.Parameters.AddWithValue("s", model.Match.SeasonNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Lineup.Add(new LineupPlayerItem
                {
                    PersonNo = r.GetInt32(0),
                    PlayerName = r.GetString(1),
                    PositionName = r.GetString(2),
                    ShirtNumber = r.GetInt16(3),
                    TeamNo = r.GetInt32(4),
                    TeamName = r.GetString(5),
                    IsStarter = r.GetBoolean(6),
                    MinutesPlayed = r.GetInt16(7),
                    Goals = r.GetInt16(8),
                    Assists = r.GetInt16(9)
                });
            }
        }

        const string availSql = """
            SELECT SP."season_no", SP."team_no", T."team_name", SP."person_no",
                   PE."first_name" || ' ' || PE."last_name", POS."position_name", SP."shirt_number"
            FROM "SeasonPlayer" SP
            JOIN "Team" T ON T."team_no" = SP."team_no"
            JOIN "Person" PE ON PE."person_no" = SP."person_no"
            JOIN "Player" P ON P."person_no" = SP."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            WHERE SP."season_no" = @s
              AND SP."team_no" IN (@ht, @at)
              AND NOT EXISTS (SELECT 1 FROM "MatchPlayer" MP WHERE MP."match_no" = @m AND MP."person_no" = SP."person_no")
            ORDER BY SP."team_no", SP."shirt_number";
            """;
        await using (var cmd = new NpgsqlCommand(availSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.Match.SeasonNo);
            cmd.Parameters.AddWithValue("ht", model.Match.HomeTeamNo);
            cmd.Parameters.AddWithValue("at", model.Match.AwayTeamNo);
            cmd.Parameters.AddWithValue("m", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                var row = new SeasonPlayerAdminRow
                {
                    SeasonNo = r.GetInt32(0),
                    TeamNo = r.GetInt32(1),
                    TeamName = r.GetString(2),
                    PersonNo = r.GetInt32(3),
                    PlayerName = r.GetString(4),
                    PositionName = r.GetString(5),
                    ShirtNumber = r.GetInt16(6)
                };
                if (row.TeamNo == model.Match.HomeTeamNo) model.HomeAvailablePlayers.Add(row);
                else model.AwayAvailablePlayers.Add(row);
            }
        }

        const string goalsSql = """
            SELECT G."goal_no", G."match_no", G."team_no", T."team_name",
                   G."person_no", PE."first_name" || ' ' || PE."last_name",
                   G."goal_minute", G."goal_type", G."assist_person_no",
                   CASE WHEN APE."person_no" IS NOT NULL THEN APE."first_name" || ' ' || APE."last_name" ELSE NULL END
            FROM "Goal" G
            JOIN "Team" T ON T."team_no" = G."team_no"
            JOIN "Person" PE ON PE."person_no" = G."person_no"
            LEFT JOIN "Person" APE ON APE."person_no" = G."assist_person_no"
            WHERE G."match_no" = @id
            ORDER BY G."goal_minute", G."goal_no";
            """;
        await using (var cmd = new NpgsqlCommand(goalsSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Goals.Add(new GoalEventItem
                {
                    GoalNo = r.GetInt32(0),
                    MatchNo = r.GetInt32(1),
                    TeamNo = r.GetInt32(2),
                    TeamName = r.GetString(3),
                    ScorerPersonNo = r.GetInt32(4),
                    ScorerName = r.GetString(5),
                    GoalMinute = r.GetInt16(6),
                    GoalType = r.GetString(7),
                    AssistPersonNo = r.IsDBNull(8) ? null : r.GetInt32(8),
                    AssistPlayerName = r.IsDBNull(9) ? null : r.GetString(9)
                });
            }
        }

        const string cardsSql = """
            SELECT CA."card_no", CA."match_no", CA."person_no",
                   PE."first_name" || ' ' || PE."last_name",
                   MP."team_no", T."team_name", CA."card_minute", CA."card_type"
            FROM "Card" CA
            JOIN "Person" PE ON PE."person_no" = CA."person_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = CA."match_no" AND MP."person_no" = CA."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE CA."match_no" = @id
            ORDER BY CA."card_minute", CA."card_no";
            """;
        await using (var cmd = new NpgsqlCommand(cardsSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Cards.Add(new CardEventItem
                {
                    CardNo = r.GetInt32(0),
                    MatchNo = r.GetInt32(1),
                    PersonNo = r.GetInt32(2),
                    PlayerName = r.GetString(3),
                    TeamNo = r.GetInt32(4),
                    TeamName = r.GetString(5),
                    CardMinute = r.GetInt16(6),
                    CardType = r.GetString(7)
                });
            }
        }

        const string refSql = """
            SELECT MR."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name",
                   RF."referee_category", RF."fifa_since_year", MR."referee_role"
            FROM "MatchReferee" MR
            JOIN "Referee" RF ON RF."person_no" = MR."person_no"
            JOIN "Person" PE ON PE."person_no" = MR."person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE MR."match_no" = @id
            ORDER BY MR."referee_role";
            """;
        await using (var cmd = new NpgsqlCommand(refSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.AssignedReferees.Add(new MatchRefereeItem
                {
                    PersonNo = r.GetInt32(0),
                    RefereeName = r.GetString(1),
                    Nationality = r.GetString(2),
                    RefereeCategory = r.GetString(3),
                    FifaSinceYear = r.IsDBNull(4) ? null : r.GetInt16(4),
                    RefereeRole = r.GetString(5)
                });
            }
        }

        const string allRefSql = """
            SELECT RF."person_no", PE."first_name" || ' ' || PE."last_name", C."Country_name", RF."referee_category", RF."fifa_since_year"
            FROM "Referee" RF
            JOIN "Person" PE ON PE."person_no" = RF."person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            ORDER BY PE."last_name";
            """;
        await using (var cmd = new NpgsqlCommand(allRefSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.AllReferees.Add(new RefereeAdminRow
                {
                    PersonNo = r.GetInt32(0),
                    FullName = r.GetString(1),
                    Nationality = r.GetString(2),
                    RefereeCategory = r.GetString(3),
                    FifaSinceYear = r.IsDBNull(4) ? null : r.GetInt16(4)
                });
            }
        }

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> ToggleMatchPlayed(int matchNo, bool isPlayed)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """UPDATE "Match" SET "is_played" = @played WHERE "match_no" = @id;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("played", isPlayed);
            cmd.Parameters.AddWithValue("id", matchNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = isPlayed ? "Match marked as PLAYED (Full Time result finalized)." : "Match set back to UPCOMING.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddMatchPlayer(int matchNo, int seasonNo, int teamNo, int personNo, bool isStarter, short minutesPlayed)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                INSERT INTO "MatchPlayer" ("match_no", "person_no", "is_starter", "minutes_played", "goals", "assists", "season_no", "team_no")
                VALUES (@m, @p, @st, @min, 0, 0, @s, @t);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            cmd.Parameters.AddWithValue("p", personNo);
            cmd.Parameters.AddWithValue("st", isStarter);
            cmd.Parameters.AddWithValue("min", minutesPlayed);
            cmd.Parameters.AddWithValue("s", seasonNo);
            cmd.Parameters.AddWithValue("t", teamNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Player added to match lineup.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    private static async Task EnsureDefaultStartingLineupAsync(NpgsqlConnection connection, int matchNo, int seasonNo, int homeTeamNo, int awayTeamNo)
    {
        await using (var lockCmd = new NpgsqlCommand("""SELECT "is_finalized" FROM "Season" WHERE "season_no" = @s;""", connection))
        {
            lockCmd.Parameters.AddWithValue("s", seasonNo);
            var isFinalized = await lockCmd.ExecuteScalarAsync();
            if (isFinalized is true) return;
        }

        foreach (var teamNo in new[] { homeTeamNo, awayTeamNo })
        {
            const string existsSql = """
                SELECT COUNT(*) FROM "MatchPlayer"
                WHERE "match_no" = @m AND "team_no" = @t;
                """;
            await using var checkCmd = new NpgsqlCommand(existsSql, connection);
            checkCmd.Parameters.AddWithValue("m", matchNo);
            checkCmd.Parameters.AddWithValue("t", teamNo);
            var existingCount = Convert.ToInt64(await checkCmd.ExecuteScalarAsync());
            if (existingCount > 0) continue;

            const string insertDefaultXiSql = """
                WITH ranked AS (
                    SELECT SP."season_no", SP."team_no", SP."person_no",
                           ROW_NUMBER() OVER (
                               ORDER BY CASE WHEN POS."position_name" = 'Goalkeeper' THEN 0 ELSE 1 END,
                                        SP."shirt_number"
                           ) AS rn
                    FROM "SeasonPlayer" SP
                    JOIN "Player" P ON P."person_no" = SP."person_no"
                    JOIN "Position" POS ON POS."position_no" = P."position_no"
                    WHERE SP."season_no" = @s AND SP."team_no" = @t
                )
                INSERT INTO "MatchPlayer" ("match_no", "person_no", "is_starter", "minutes_played", "goals", "assists", "season_no", "team_no")
                SELECT @m, R."person_no", TRUE, 90, 0, 0, R."season_no", R."team_no"
                FROM ranked R
                WHERE R.rn <= 11
                ON CONFLICT ("match_no", "person_no") DO NOTHING;
                """;
            await using var insCmd = new NpgsqlCommand(insertDefaultXiSql, connection);
            insCmd.Parameters.AddWithValue("m", matchNo);
            insCmd.Parameters.AddWithValue("s", seasonNo);
            insCmd.Parameters.AddWithValue("t", teamNo);
            await insCmd.ExecuteNonQueryAsync();
        }
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UpdateMatchPlayer(int matchNo, int oldPersonNo, int newPersonNo, bool isStarter, short minutesPlayed)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            if (newPersonNo == oldPersonNo)
            {
                const string updateMetaSql = """
                    UPDATE "MatchPlayer"
                    SET "is_starter" = @st, "minutes_played" = @min
                    WHERE "match_no" = @m AND "person_no" = @old;
                    """;
                await using var cmd = new NpgsqlCommand(updateMetaSql, connection);
                cmd.Parameters.AddWithValue("st", isStarter);
                cmd.Parameters.AddWithValue("min", minutesPlayed);
                cmd.Parameters.AddWithValue("m", matchNo);
                cmd.Parameters.AddWithValue("old", oldPersonNo);
                await cmd.ExecuteNonQueryAsync();

                TempData["Success"] = "Lineup player updated.";
            }
            else
            {
                const string eventCheckSql = """
                    SELECT
                        (SELECT COUNT(*) FROM "Goal" WHERE "match_no" = @m AND ("person_no" = @old OR "assist_person_no" = @old)) +
                        (SELECT COUNT(*) FROM "Card" WHERE "match_no" = @m AND "person_no" = @old);
                    """;
                await using (var chk = new NpgsqlCommand(eventCheckSql, connection))
                {
                    chk.Parameters.AddWithValue("m", matchNo);
                    chk.Parameters.AddWithValue("old", oldPersonNo);
                    if (Convert.ToInt64(await chk.ExecuteScalarAsync()) > 0)
                    {
                        TempData["Error"] = "Cannot replace a player who already has recorded goals, assists, or cards in this match. Delete those match events first.";
                        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
                    }
                }

                const string swapSql = """
                    UPDATE "MatchPlayer"
                    SET "person_no" = @newp, "is_starter" = @st, "minutes_played" = @min
                    WHERE "match_no" = @m AND "person_no" = @old;
                    """;
                await using var cmd = new NpgsqlCommand(swapSql, connection);
                cmd.Parameters.AddWithValue("newp", newPersonNo);
                cmd.Parameters.AddWithValue("st", isStarter);
                cmd.Parameters.AddWithValue("min", minutesPlayed);
                cmd.Parameters.AddWithValue("m", matchNo);
                cmd.Parameters.AddWithValue("old", oldPersonNo);
                await cmd.ExecuteNonQueryAsync();

                TempData["Success"] = "Lineup player replaced successfully.";
            }
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AutoLoadSquads(int matchNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                WITH ranked AS (
                    SELECT M."match_no", SP."season_no", SP."team_no", SP."person_no",
                           ROW_NUMBER() OVER (
                               PARTITION BY SP."team_no"
                               ORDER BY CASE WHEN POS."position_name" = 'Goalkeeper' THEN 0 ELSE 1 END,
                                        SP."shirt_number"
                           ) AS rn
                    FROM "Match" M
                    JOIN "SeasonPlayer" SP
                        ON SP."season_no" = M."season_no"
                       AND SP."team_no" IN (M."home_team_no", M."away_team_no")
                    JOIN "Player" P ON P."person_no" = SP."person_no"
                    JOIN "Position" POS ON POS."position_no" = P."position_no"
                    WHERE M."match_no" = @m
                )
                INSERT INTO "MatchPlayer" ("match_no", "person_no", "is_starter", "minutes_played", "goals", "assists", "season_no", "team_no")
                SELECT R."match_no", R."person_no", TRUE, 90, 0, 0, R."season_no", R."team_no"
                FROM ranked R
                WHERE R.rn <= 11
                ON CONFLICT ("match_no", "person_no") DO NOTHING;
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            int inserted = await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = inserted > 0
                ? $"Loaded {inserted} default starting XI player(s) into the match lineup."
                : "Default starting XI players are already in the lineup.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RemoveMatchPlayer(int matchNo, int personNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "MatchPlayer" WHERE "match_no" = @m AND "person_no" = @p;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            cmd.Parameters.AddWithValue("p", personNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Player removed from lineup.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddGoal(int matchNo, int scorerPersonNo, short goalMinute, string goalType, int? assistPersonNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int homeTeamNo, awayTeamNo, scorerTeamNo;
            const string lookupSql = """
                SELECT M."home_team_no", M."away_team_no", MP."team_no"
                FROM "Match" M
                JOIN "MatchPlayer" MP ON MP."match_no" = M."match_no" AND MP."person_no" = @p
                WHERE M."match_no" = @m;
                """;
            await using (var cmd = new NpgsqlCommand(lookupSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("m", matchNo);
                cmd.Parameters.AddWithValue("p", scorerPersonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                if (!await r.ReadAsync())
                {
                    TempData["Error"] = "Selected scorer is not in the match lineup.";
                    return RedirectToAction(nameof(MatchManage), new { id = matchNo });
                }
                homeTeamNo = r.GetInt32(0);
                awayTeamNo = r.GetInt32(1);
                scorerTeamNo = r.GetInt32(2);
            }

            bool isNormalGoal = string.Equals(goalType, "Normal", StringComparison.OrdinalIgnoreCase);
            bool isOwnGoal = string.Equals(goalType, "Own-goal", StringComparison.OrdinalIgnoreCase);

            if (!isNormalGoal && assistPersonNo.HasValue && assistPersonNo.Value > 0)
            {
                TempData["Error"] = $"Assists are only allowed for Normal goals (not {goalType}).";
                return RedirectToAction(nameof(MatchManage), new { id = matchNo });
            }

            int creditedTeamNo = isOwnGoal
                ? (scorerTeamNo == homeTeamNo ? awayTeamNo : homeTeamNo)
                : scorerTeamNo;
            int? resolvedAssist = isNormalGoal && assistPersonNo.HasValue && assistPersonNo.Value > 0
                ? assistPersonNo.Value
                : null;

            const string insertGoal = """
                INSERT INTO "Goal" ("match_no", "team_no", "person_no", "goal_minute", "goal_type", "assist_person_no")
                VALUES (@m, @t, @p, @min, @type, @assist);
                """;
            await using (var cmd = new NpgsqlCommand(insertGoal, connection, tx))
            {
                cmd.Parameters.AddWithValue("m", matchNo);
                cmd.Parameters.AddWithValue("t", creditedTeamNo);
                cmd.Parameters.AddWithValue("p", scorerPersonNo);
                cmd.Parameters.AddWithValue("min", goalMinute);
                cmd.Parameters.AddWithValue("type", goalType);
                cmd.Parameters.Add(new NpgsqlParameter("assist", NpgsqlTypes.NpgsqlDbType.Integer) { Value = resolvedAssist.HasValue ? resolvedAssist.Value : DBNull.Value });
                await cmd.ExecuteNonQueryAsync();
            }

            await SyncMatchPlayerGoalAssistCounts(connection, tx, matchNo);
            await tx.CommitAsync();

            TempData["Success"] = $"Goal recorded at {goalMinute}' ({goalType}) and player match stats synced!";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteGoal(int matchNo, int goalNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            const string sql = """DELETE FROM "Goal" WHERE "goal_no" = @g AND "match_no" = @m;""";
            await using (var cmd = new NpgsqlCommand(sql, connection, tx))
            {
                cmd.Parameters.AddWithValue("g", goalNo);
                cmd.Parameters.AddWithValue("m", matchNo);
                await cmd.ExecuteNonQueryAsync();
            }

            await SyncMatchPlayerGoalAssistCounts(connection, tx, matchNo);
            await tx.CommitAsync();

            TempData["Success"] = "Goal deleted and player stats recalculated.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    private static async Task SyncMatchPlayerGoalAssistCounts(NpgsqlConnection connection, NpgsqlTransaction tx, int matchNo)
    {
        const string syncSql = """
            UPDATE "MatchPlayer" MP
            SET
                "goals" = COALESCE((
                    SELECT COUNT(*)::smallint FROM "Goal" G
                    WHERE G."match_no" = MP."match_no"
                      AND G."person_no" = MP."person_no"
                      AND G."goal_type" <> 'Own-goal'
                ), 0),
                "assists" = COALESCE((
                    SELECT COUNT(*)::smallint FROM "Goal" G
                    WHERE G."match_no" = MP."match_no"
                      AND G."assist_person_no" = MP."person_no"
                ), 0)
            WHERE MP."match_no" = @m;
            """;
        await using var cmd = new NpgsqlCommand(syncSql, connection, tx);
        cmd.Parameters.AddWithValue("m", matchNo);
        await cmd.ExecuteNonQueryAsync();
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddCard(int matchNo, int personNo, short cardMinute, string cardType)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """
                INSERT INTO "Card" ("match_no", "person_no", "card_minute", "card_type")
                VALUES (@m, @p, @min, @type);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            cmd.Parameters.AddWithValue("p", personNo);
            cmd.Parameters.AddWithValue("min", cardMinute);
            cmd.Parameters.AddWithValue("type", cardType);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"{cardType} card recorded at {cardMinute}'.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteCard(int matchNo, int cardNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "Card" WHERE "card_no" = @c AND "match_no" = @m;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("c", cardNo);
            cmd.Parameters.AddWithValue("m", matchNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Card deleted.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AssignMatchReferee(int matchNo, int personNo, string refereeRole)
    {
        try
        {
            var normalizedRole = refereeRole.Trim();

            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string roleCheckSql = """
                SELECT COUNT(*) FROM "MatchReferee"
                WHERE "match_no" = @m AND LOWER(TRIM("referee_role")) = LOWER(@role);
                """;
            await using (var chkRole = new NpgsqlCommand(roleCheckSql, connection))
            {
                chkRole.Parameters.AddWithValue("m", matchNo);
                chkRole.Parameters.AddWithValue("role", normalizedRole);
                if (Convert.ToInt64(await chkRole.ExecuteScalarAsync()) > 0)
                {
                    TempData["Error"] = $"A referee is already assigned as '{normalizedRole}' for this match. Remove the current official before reassigning.";
                    return RedirectToAction(nameof(MatchManage), new { id = matchNo });
                }
            }

            const string refCheckSql = """
                SELECT COUNT(*) FROM "MatchReferee"
                WHERE "match_no" = @m AND "person_no" = @p;
                """;
            await using (var chkRef = new NpgsqlCommand(refCheckSql, connection))
            {
                chkRef.Parameters.AddWithValue("m", matchNo);
                chkRef.Parameters.AddWithValue("p", personNo);
                if (Convert.ToInt64(await chkRef.ExecuteScalarAsync()) > 0)
                {
                    TempData["Error"] = "This referee is already assigned to another position in this match.";
                    return RedirectToAction(nameof(MatchManage), new { id = matchNo });
                }
            }

            const string sql = """
                INSERT INTO "MatchReferee" ("match_no", "person_no", "referee_role")
                VALUES (@m, @p, @role);
                """;
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            cmd.Parameters.AddWithValue("p", personNo);
            cmd.Parameters.AddWithValue("role", normalizedRole);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = $"Referee assigned as {normalizedRole}.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RemoveMatchReferee(int matchNo, int personNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();

            const string sql = """DELETE FROM "MatchReferee" WHERE "match_no" = @m AND "person_no" = @p;""";
            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("m", matchNo);
            cmd.Parameters.AddWithValue("p", personNo);
            await cmd.ExecuteNonQueryAsync();

            TempData["Success"] = "Referee unassigned from match.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(MatchManage), new { id = matchNo });
    }

    public async Task<IActionResult> Tickets()
    {
        var model = new AdminTicketsViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string ticketsSql = """
            SELECT TK."ticket_no", TK."match_no",
                   HT."team_name" || ' vs ' || AT."team_name",
                   STG."stage_name", SE."season_name", STD."stadium_name",
                   M."match_datetime", TK."fan_no",
                   PE."first_name" || ' ' || PE."last_name", F."email",
                   TK."seat_number", TK."price"
            FROM "Ticket" TK
            JOIN "Match" M ON M."match_no" = TK."match_no"
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            JOIN "Fan" F ON F."person_no" = TK."fan_no"
            JOIN "Person" PE ON PE."person_no" = F."person_no"
            ORDER BY TK."ticket_no" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(ticketsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Tickets.Add(new TicketItemViewModel
                {
                    TicketNo = r.GetInt32(0),
                    MatchNo = r.GetInt32(1),
                    MatchLabel = r.GetString(2),
                    StageName = r.GetString(3),
                    SeasonName = r.GetString(4),
                    StadiumName = r.GetString(5),
                    MatchDatetime = r.GetDateTime(6),
                    FanNo = r.GetInt32(7),
                    FanName = r.GetString(8),
                    FanEmail = r.GetString(9),
                    SeatNumber = r.GetString(10),
                    Price = r.GetDecimal(11)
                });
            }
        }

        const string fansSql = """
            SELECT F."person_no", PE."first_name", PE."last_name", F."email", C."Country_name",
                   (SELECT COUNT(*) FROM "Ticket" TK WHERE TK."fan_no" = F."person_no")
            FROM "Fan" F
            JOIN "Person" PE ON PE."person_no" = F."person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            ORDER BY PE."last_name";
            """;
        await using (var cmd = new NpgsqlCommand(fansSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                model.Fans.Add(new FanAccountInfo
                {
                    PersonNo = r.GetInt32(0),
                    FirstName = r.GetString(1),
                    LastName = r.GetString(2),
                    Email = r.GetString(3),
                    Nationality = r.GetString(4),
                    TicketCount = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        const string matchesSql = """
            SELECT M."match_no", HT."team_name" || ' vs ' || AT."team_name", M."match_datetime", STG."stage_name", M."is_played"
            FROM "Match" M
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            WHERE M."is_played" = FALSE AND M."match_datetime" > NOW()
            ORDER BY M."match_datetime" ASC;
            """;
        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                var mno = r.GetInt32(0);
                var stg = r.GetString(3);
                model.Matches.Add(new MatchSummaryItem
                {
                    MatchNo = mno,
                    HomeTeamName = r.GetString(1),
                    MatchDatetime = r.GetDateTime(2),
                    StageName = stg,
                    IsPlayed = r.GetBoolean(4),
                    TicketPrice = _priceService.GetPrice(mno, stg)
                });
            }
        }

        return View(model);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public IActionResult SetMatchTicketPrice(int matchNo, decimal price, string? returnTo)
    {
        if (price < 0)
        {
            TempData["Error"] = "Ticket price cannot be negative.";
        }
        else
        {
            _priceService.SetPrice(matchNo, price);
            TempData["Success"] = $"Official ticket price updated to €{price:N2}.";
        }

        if (returnTo == "MatchManage")
            return RedirectToAction(nameof(MatchManage), new { id = matchNo });

        return RedirectToAction(nameof(Tickets));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AdminDeleteTicket(int ticketNo)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var cmd = new NpgsqlCommand("""DELETE FROM "Ticket" WHERE "ticket_no" = @id;""", connection);
            cmd.Parameters.AddWithValue("id", ticketNo);
            await cmd.ExecuteNonQueryAsync();
            TempData["Success"] = $"Ticket #{ticketNo} deleted.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Tickets));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SeedDemoData()
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            string[] stageNames = ["Qualifying Round", "League Phase", "Knockout", "Final"];
            var stageIds = new Dictionary<string, int>();
            foreach (var st in stageNames)
            {
                const string sSql = """
                    INSERT INTO "Stage" ("stage_name") VALUES (@n)
                    ON CONFLICT ("stage_name") DO UPDATE SET "stage_name" = EXCLUDED."stage_name"
                    RETURNING "stage_no";
                    """;
                await using var cmd = new NpgsqlCommand(sSql, connection, tx);
                cmd.Parameters.AddWithValue("n", st);
                stageIds[st] = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            int seasonNo;
            await using (var cmd = new NpgsqlCommand("""SELECT "season_no" FROM "Season" ORDER BY "season_no" ASC LIMIT 1;""", connection, tx))
            {
                var res = await cmd.ExecuteScalarAsync();
                if (res == null)
                {
                    await using var ins = new NpgsqlCommand("""INSERT INTO "Season" ("season_name", "is_finalized") VALUES ('2026-2027', FALSE) RETURNING "season_no";""", connection, tx);
                    seasonNo = Convert.ToInt32(await ins.ExecuteScalarAsync());
                }
                else seasonNo = Convert.ToInt32(res);
            }

            var teams = new List<(int TeamNo, string Name, int StadiumNo, int CountryNo)>();
            const string pickTeamsSql = """
                SELECT T."team_no", T."team_name", T."stadium_no", T."country_no"
                FROM "SeasonTeam" ST
                JOIN "Team" T ON T."team_no" = ST."team_no"
                WHERE ST."season_no" = @s
                ORDER BY T."team_no"
                LIMIT 6;
                """;
            await using (var cmd = new NpgsqlCommand(pickTeamsSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("s", seasonNo);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                    teams.Add((r.GetInt32(0), r.GetString(1), r.GetInt32(2), r.GetInt32(3)));
            }

            if (teams.Count < 4)
            {
                TempData["Error"] = "Need at least 4 teams registered in a season before seeding demo matches.";
                return RedirectToAction(nameof(Index));
            }

            long existingMatches;
            await using (var cmd = new NpgsqlCommand("""SELECT COUNT(*) FROM "Match" WHERE "season_no" = @s;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("s", seasonNo);
                existingMatches = Convert.ToInt64(await cmd.ExecuteScalarAsync());
            }

            if (existingMatches > 0)
            {
                await tx.CommitAsync();
                TempData["Success"] = "Stages ensured. Matches already exist for this season — skipped duplicate match seeding.";
                return RedirectToAction(nameof(Index));
            }

            var coachNames = new[] { ("Ruben", "Amorim"), ("Mikel", "Arteta"), ("Diego", "Simeone"), ("Hansi", "Flick"), ("Vincent", "Kompany"), ("Niko", "Kovac") };
            for (int i = 0; i < teams.Count; i++)
            {
                int pno = await InsertPerson(connection, tx, coachNames[i].Item1, coachNames[i].Item2, "Coach", teams[i].CountryNo, new DateTime(1980 + i, 3, 15));
                await using var cmd = new NpgsqlCommand("""
                    INSERT INTO "Coach" ("person_no", "team_no", "coach_role", "license_level")
                    VALUES (@p, @t, 'Head Coach', 'UEFA Pro');
                    """, connection, tx);
                cmd.Parameters.AddWithValue("p", pno);
                cmd.Parameters.AddWithValue("t", teams[i].TeamNo);
                await cmd.ExecuteNonQueryAsync();
            }

            var refIds = new List<int>();
            var refs = new[] { ("Szymon", "Marciniak", "Elite", (short)2011), ("Clement", "Turpin", "Elite", (short)2010), ("Daniele", "Orsato", "Elite", (short)2010) };
            foreach (var rf in refs)
            {
                int pno = await InsertPerson(connection, tx, rf.Item1, rf.Item2, "Referee", teams[0].CountryNo, new DateTime(1981, 1, 7));
                await using var cmd = new NpgsqlCommand("""
                    INSERT INTO "Referee" ("person_no", "referee_category", "fifa_since_year")
                    VALUES (@p, @cat, @yr);
                    """, connection, tx);
                cmd.Parameters.AddWithValue("p", pno);
                cmd.Parameters.AddWithValue("cat", rf.Item3);
                cmd.Parameters.AddWithValue("yr", rf.Item4);
                await cmd.ExecuteNonQueryAsync();
                refIds.Add(pno);
            }

            var teamPlayers = new Dictionary<int, List<int>>();
            var sampleRoster = new (string Fn, string Ln, int Pos, short Height, short Shirt)[]
            {
                ("Marcus", "Vance", 4, 184, 9),
                ("Luka", "Kovacic", 3, 178, 8),
                ("Marco", "Silva", 2, 188, 4),
                ("Bukayo", "Saka", 4, 178, 7),
                ("Martin", "Odegaard", 3, 178, 11),
                ("William", "Saliba", 2, 192, 2),
                ("Julian", "Alvarez", 4, 170, 19),
                ("Antoine", "Griezmann", 3, 176, 17),
                ("Jan", "Oblak", 1, 188, 13),
                ("Lamine", "Yamal", 4, 180, 19),
                ("Pedri", "Gonzalez", 3, 174, 8),
                ("Pau", "Cubarsi", 2, 184, 5),
                ("Harry", "Kane", 4, 188, 9),
                ("Jamal", "Musiala", 3, 184, 42),
                ("Joshua", "Kimmich", 2, 177, 6),
                ("Serhou", "Guirassy", 4, 187, 9),
                ("Julian", "Brandt", 3, 185, 10),
                ("Nico", "Schlotterbeck", 2, 191, 4)
            };

            for (int tIdx = 0; tIdx < teams.Count; tIdx++)
            {
                var team = teams[tIdx];
                teamPlayers[team.TeamNo] = new List<int>();

                await using (var cmd = new NpgsqlCommand("""SELECT "person_no" FROM "SeasonPlayer" WHERE "season_no" = @s AND "team_no" = @t;""", connection, tx))
                {
                    cmd.Parameters.AddWithValue("s", seasonNo);
                    cmd.Parameters.AddWithValue("t", team.TeamNo);
                    await using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync()) teamPlayers[team.TeamNo].Add(r.GetInt32(0));
                }

                for (int k = 0; k < 3; k++)
                {
                    var sp = sampleRoster[tIdx * 3 + k];
                    int pno = await InsertPerson(connection, tx, sp.Fn, sp.Ln, "Player", team.CountryNo, new DateTime(1996 + k, 5, 10 + tIdx));
                    await using (var cmd = new NpgsqlCommand("""INSERT INTO "Player" ("person_no", "position_no", "height_cm") VALUES (@p, @pos, @h);""", connection, tx))
                    {
                        cmd.Parameters.AddWithValue("p", pno);
                        cmd.Parameters.AddWithValue("pos", sp.Pos);
                        cmd.Parameters.AddWithValue("h", sp.Height);
                        await cmd.ExecuteNonQueryAsync();
                    }

                    short shirt = sp.Shirt;
                    while (true)
                    {
                        await using var chk = new NpgsqlCommand("""SELECT COUNT(*) FROM "SeasonPlayer" WHERE "season_no" = @s AND "team_no" = @t AND "shirt_number" = @sh;""", connection, tx);
                        chk.Parameters.AddWithValue("s", seasonNo);
                        chk.Parameters.AddWithValue("t", team.TeamNo);
                        chk.Parameters.AddWithValue("sh", shirt);
                        if (Convert.ToInt64(await chk.ExecuteScalarAsync()) == 0) break;
                        shirt++;
                    }

                    await using (var cmd = new NpgsqlCommand("""INSERT INTO "SeasonPlayer" ("season_no", "team_no", "person_no", "shirt_number") VALUES (@s, @t, @p, @sh);""", connection, tx))
                    {
                        cmd.Parameters.AddWithValue("s", seasonNo);
                        cmd.Parameters.AddWithValue("t", team.TeamNo);
                        cmd.Parameters.AddWithValue("p", pno);
                        cmd.Parameters.AddWithValue("sh", shirt);
                        await cmd.ExecuteNonQueryAsync();
                    }
                    teamPlayers[team.TeamNo].Add(pno);
                }
            }

            var matchSpecs = new (int H, int A, string Stage, DateTime Dt, bool Played)[]
            {
                (0, 1, "League Phase", new DateTime(2026, 9, 16, 20, 0, 0), true),
                (2, 3, "League Phase", new DateTime(2026, 9, 17, 20, 0, 0), true),
                (1, 2, "League Phase", new DateTime(2026, 10, 1, 20, 0, 0), true),
                (3, 0, "Knockout", new DateTime(2026, 11, 5, 20, 0, 0), true),
                (0, 2, "Knockout", new DateTime(2027, 2, 18, 20, 0, 0), false),
                (1, 3, "Final", new DateTime(2027, 5, 29, 20, 0, 0), false)
            };

            var createdMatchNos = new List<int>();
            for (int i = 0; i < matchSpecs.Length; i++)
            {
                var ms = matchSpecs[i];
                var home = teams[ms.H];
                var away = teams[ms.A];

                int matchNo;
                await using (var cmd = new NpgsqlCommand("""
                    INSERT INTO "Match" ("season_no", "stage_no", "home_team_no", "away_team_no", "stadium_no", "match_datetime", "is_played")
                    VALUES (@s, @st, @ht, @at, @std, @dt, @pl) RETURNING "match_no";
                    """, connection, tx))
                {
                    cmd.Parameters.AddWithValue("s", seasonNo);
                    cmd.Parameters.AddWithValue("st", stageIds[ms.Stage]);
                    cmd.Parameters.AddWithValue("ht", home.TeamNo);
                    cmd.Parameters.AddWithValue("at", away.TeamNo);
                    cmd.Parameters.AddWithValue("std", home.StadiumNo);
                    cmd.Parameters.AddWithValue("dt", ms.Dt);
                    cmd.Parameters.AddWithValue("pl", ms.Played);
                    matchNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
                }
                createdMatchNos.Add(matchNo);

                await using (var cmd = new NpgsqlCommand("""
                    INSERT INTO "MatchReferee" ("match_no", "person_no", "referee_role")
                    VALUES (@m, @r, 'Main Referee');
                    """, connection, tx))
                {
                    cmd.Parameters.AddWithValue("m", matchNo);
                    cmd.Parameters.AddWithValue("r", refIds[i % refIds.Count]);
                    await cmd.ExecuteNonQueryAsync();
                }

                if (ms.Played)
                {
                    var hPlayers = teamPlayers[home.TeamNo];
                    var aPlayers = teamPlayers[away.TeamNo];
                    foreach (var pno in hPlayers)
                    {
                        await using var cmd = new NpgsqlCommand("""
                            INSERT INTO "MatchPlayer" ("match_no", "person_no", "is_starter", "minutes_played", "goals", "assists", "season_no", "team_no")
                            VALUES (@m, @p, TRUE, 90, 0, 0, @s, @t);
                            """, connection, tx);
                        cmd.Parameters.AddWithValue("m", matchNo);
                        cmd.Parameters.AddWithValue("p", pno);
                        cmd.Parameters.AddWithValue("s", seasonNo);
                        cmd.Parameters.AddWithValue("t", home.TeamNo);
                        await cmd.ExecuteNonQueryAsync();
                    }
                    foreach (var pno in aPlayers)
                    {
                        await using var cmd = new NpgsqlCommand("""
                            INSERT INTO "MatchPlayer" ("match_no", "person_no", "is_starter", "minutes_played", "goals", "assists", "season_no", "team_no")
                            VALUES (@m, @p, TRUE, 90, 0, 0, @s, @t);
                            """, connection, tx);
                        cmd.Parameters.AddWithValue("m", matchNo);
                        cmd.Parameters.AddWithValue("p", pno);
                        cmd.Parameters.AddWithValue("s", seasonNo);
                        cmd.Parameters.AddWithValue("t", away.TeamNo);
                        await cmd.ExecuteNonQueryAsync();
                    }

                    await InsertGoal(connection, tx, matchNo, home.TeamNo, hPlayers[0], (short)(18 + i * 5), "Normal", hPlayers.Count > 1 ? hPlayers[1] : null);
                    await InsertGoal(connection, tx, matchNo, away.TeamNo, aPlayers[0], (short)(42 + i * 3), "Set-piece", aPlayers.Count > 1 ? aPlayers[1] : null);
                    if (i % 2 == 0)
                    {
                        await InsertGoal(connection, tx, matchNo, home.TeamNo, hPlayers[0], (short)(74 + i * 2), "Penalty", null);
                    }
                    await SyncMatchPlayerGoalAssistCounts(connection, tx, matchNo);

                    await using (var cmd = new NpgsqlCommand("""INSERT INTO "Card" ("match_no", "person_no", "card_minute", "card_type") VALUES (@m, @p, @min, 'Yellow');""", connection, tx))
                    {
                        cmd.Parameters.AddWithValue("m", matchNo);
                        cmd.Parameters.AddWithValue("p", aPlayers[^1]);
                        cmd.Parameters.AddWithValue("min", (short)(55 + i * 4));
                        await cmd.ExecuteNonQueryAsync();
                    }
                    if (i == 1)
                    {
                        await using var cmd = new NpgsqlCommand("""INSERT INTO "Card" ("match_no", "person_no", "card_minute", "card_type") VALUES (@m, @p, 82, 'Red');""", connection, tx);
                        cmd.Parameters.AddWithValue("m", matchNo);
                        cmd.Parameters.AddWithValue("p", hPlayers[^1]);
                        await cmd.ExecuteNonQueryAsync();
                    }
                }
            }

            int fan1 = await InsertPerson(connection, tx, "Alex", "Morgan", "Fan", teams[0].CountryNo, new DateTime(1998, 6, 12));
            await using (var cmd = new NpgsqlCommand("""INSERT INTO "Fan" ("person_no", "email") VALUES (@p, 'alex.ucl@gmail.com') ON CONFLICT ("email") DO NOTHING;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", fan1);
                await cmd.ExecuteNonQueryAsync();
            }

            int fan2 = await InsertPerson(connection, tx, "Elena", "Rossi", "Fan", teams[1].CountryNo, new DateTime(1995, 11, 22));
            await using (var cmd = new NpgsqlCommand("""INSERT INTO "Fan" ("person_no", "email") VALUES (@p, 'elena.rossi@outlook.com') ON CONFLICT ("email") DO NOTHING;""", connection, tx))
            {
                cmd.Parameters.AddWithValue("p", fan2);
                await cmd.ExecuteNonQueryAsync();
            }

            await using (var cmd = new NpgsqlCommand("""INSERT INTO "Ticket" ("match_no", "fan_no", "seat_number", "price") VALUES (@m, @f, 'VIP-01', 145.00), (@m2, @f2, 'A-104', 85.00);""", connection, tx))
            {
                cmd.Parameters.AddWithValue("m", createdMatchNos[^1]);
                cmd.Parameters.AddWithValue("f", fan1);
                cmd.Parameters.AddWithValue("m2", createdMatchNos[^2]);
                cmd.Parameters.AddWithValue("f2", fan2);
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = "Sample Champions League tournament data seeded successfully! Stages, players, coaches, referees, 6 matches, lineups, goals, cards, quotas, fans & tickets are ready to explore.";
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
        }
        return RedirectToAction(nameof(Index));
    }

    private static async Task<int> InsertPerson(NpgsqlConnection conn, NpgsqlTransaction tx, string fn, string ln, string type, int natNo, DateTime dob)
    {
        const string sql = """
            INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
            VALUES (@fn, @ln, @dob, @type, @nat) RETURNING "person_no";
            """;
        await using var cmd = new NpgsqlCommand(sql, conn, tx);
        cmd.Parameters.AddWithValue("fn", fn);
        cmd.Parameters.AddWithValue("ln", ln);
        cmd.Parameters.AddWithValue("dob", dob.Date);
        cmd.Parameters.AddWithValue("type", type);
        cmd.Parameters.AddWithValue("nat", natNo);
        return Convert.ToInt32(await cmd.ExecuteScalarAsync());
    }

    private static async Task InsertGoal(NpgsqlConnection conn, NpgsqlTransaction tx, int matchNo, int teamNo, int scorerNo, short minute, string type, int? assistNo)
    {
        const string sql = """
            INSERT INTO "Goal" ("match_no", "team_no", "person_no", "goal_minute", "goal_type", "assist_person_no")
            VALUES (@m, @t, @p, @min, @type, @a);
            """;
        await using var cmd = new NpgsqlCommand(sql, conn, tx);
        cmd.Parameters.AddWithValue("m", matchNo);
        cmd.Parameters.AddWithValue("t", teamNo);
        cmd.Parameters.AddWithValue("p", scorerNo);
        cmd.Parameters.AddWithValue("min", minute);
        cmd.Parameters.AddWithValue("type", type);
        cmd.Parameters.Add(new NpgsqlParameter("a", NpgsqlTypes.NpgsqlDbType.Integer) { Value = assistNo.HasValue ? assistNo.Value : DBNull.Value });
        await cmd.ExecuteNonQueryAsync();
    }
}
