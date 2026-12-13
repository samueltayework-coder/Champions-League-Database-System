using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class TeamsController : Controller
{
    private readonly Database _database;

    public TeamsController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index(int? seasonNo, string? search, string? country)
    {
        var teams = new List<Team>();
        var seasons = new List<SeasonOption>();
        var countries = new List<string>();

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
                seasons.Add(new SeasonOption
                {
                    SeasonNo = r.GetInt32(0),
                    SeasonName = r.GetString(1),
                    IsFinalized = r.GetBoolean(2)
                });
            }
        }

        string? selectedSeasonName = null;
        if (seasonNo.HasValue && seasons.Any(s => s.SeasonNo == seasonNo.Value))
        {
            selectedSeasonName = seasons.First(s => s.SeasonNo == seasonNo.Value).SeasonName;

            const string sql = """
                SELECT
                    T."team_no",
                    T."team_name",
                    T."stadium_no",
                    S."stadium_name",
                    S."capacity",
                    T."country_no",
                    C."Country_name",
                    C."is_uefa_member"
                FROM "SeasonTeam" ST
                JOIN "Team" T ON T."team_no" = ST."team_no"
                JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
                JOIN "Country" C ON C."Country_no" = T."country_no"
                WHERE ST."season_no" = @seasonNo
                  AND (@search IS NULL OR T."team_name" ILIKE '%' || @search || '%' OR S."stadium_name" ILIKE '%' || @search || '%')
                  AND (@country IS NULL OR C."Country_name" = @country)
                ORDER BY T."team_name";
                """;

            await using (var command = new NpgsqlCommand(sql, connection))
            {
                command.Parameters.AddWithValue("seasonNo", seasonNo.Value);
                command.Parameters.Add(new NpgsqlParameter("search", NpgsqlTypes.NpgsqlDbType.Text)
                {
                    Value = string.IsNullOrWhiteSpace(search) ? DBNull.Value : search
                });
                command.Parameters.Add(new NpgsqlParameter("country", NpgsqlTypes.NpgsqlDbType.Text)
                {
                    Value = string.IsNullOrWhiteSpace(country) ? DBNull.Value : country
                });

                await using var reader = await command.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                {
                    teams.Add(new Team
                    {
                        TeamNo = reader.GetInt32(0),
                        TeamName = reader.GetString(1),
                        StadiumNo = reader.GetInt32(2),
                        StadiumName = reader.GetString(3),
                        StadiumCapacity = reader.GetInt32(4),
                        CountryNo = reader.GetInt32(5),
                        CountryName = reader.GetString(6),
                        IsUefaMember = reader.GetBoolean(7)
                    });
                }
            }

            const string countrySql = """
                SELECT DISTINCT C."Country_name"
                FROM "SeasonTeam" ST
                JOIN "Team" T ON T."team_no" = ST."team_no"
                JOIN "Country" C ON C."Country_no" = T."country_no"
                WHERE ST."season_no" = @seasonNo
                ORDER BY C."Country_name";
                """;
            await using (var cmd = new NpgsqlCommand(countrySql, connection))
            {
                cmd.Parameters.AddWithValue("seasonNo", seasonNo.Value);
                await using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync()) countries.Add(r.GetString(0));
            }
        }
        else
        {
            seasonNo = null;
        }

        ViewBag.Seasons = seasons;
        ViewBag.SelectedSeasonNo = seasonNo;
        ViewBag.SelectedSeasonName = selectedSeasonName;
        ViewBag.Search = search;
        ViewBag.SelectedCountry = country;
        ViewBag.Countries = countries;

        return View(teams);
    }

    public async Task<IActionResult> Details(int id)
    {
        var model = new TeamDetailsViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string sql = """
            SELECT
                T."team_no", T."team_name",
                T."stadium_no", S."stadium_name", S."capacity",
                T."country_no", C."Country_name", C."is_uefa_member"
            FROM "Team" T
            JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
            JOIN "Country" C ON C."Country_no" = T."country_no"
            WHERE T."team_no" = @id;
            """;

        await using (var command = new NpgsqlCommand(sql, connection))
        {
            command.Parameters.AddWithValue("id", id);
            await using var reader = await command.ExecuteReaderAsync();
            if (!await reader.ReadAsync())
                return NotFound();

            model.Team = new Team
            {
                TeamNo = reader.GetInt32(0),
                TeamName = reader.GetString(1),
                StadiumNo = reader.GetInt32(2),
                StadiumName = reader.GetString(3),
                StadiumCapacity = reader.GetInt32(4),
                CountryNo = reader.GetInt32(5),
                CountryName = reader.GetString(6),
                IsUefaMember = reader.GetBoolean(7)
            };
        }

        const string coachesSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                CO."coach_role",
                CO."license_level"
            FROM "Coach" CO
            JOIN "Person" PE ON PE."person_no" = CO."person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE CO."team_no" = @id
            ORDER BY CO."coach_role";
            """;
        await using (var cmd = new NpgsqlCommand(coachesSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Coaches.Add(new CoachInfo
                {
                    PersonNo = r.GetInt32(0),
                    FullName = r.GetString(1),
                    Nationality = r.GetString(2),
                    CoachRole = r.GetString(3),
                    LicenseLevel = r.GetString(4)
                });
            }
        }

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized"
            FROM "SeasonTeam" ST
            JOIN "Season" S ON S."season_no" = ST."season_no"
            WHERE ST."team_no" = @id
            ORDER BY S."season_no" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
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
            WHERE M."home_team_no" = @id OR M."away_team_no" = @id
            ORDER BY M."match_datetime" DESC;
            """;
        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        {
            cmd.Parameters.AddWithValue("id", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                var m = new MatchSummaryItem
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
                };
                model.RecentMatches.Add(m);

                if (m.IsPlayed)
                {
                    model.TotalMatchesPlayed++;
                    int gf = m.HomeTeamNo == id ? m.HomeGoals : m.AwayGoals;
                    int ga = m.HomeTeamNo == id ? m.AwayGoals : m.HomeGoals;
                    model.GoalsScored += gf;
                    model.GoalsConceded += ga;
                    if (gf > ga) model.Wins++;
                    else if (gf == ga) model.Draws++;
                    else model.Losses++;
                }
            }
        }

        return View(model);
    }

    public async Task<IActionResult> Squad(int id, int? seasonNo)
    {
        var model = new TeamSquadViewModel { TeamNo = id };

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string teamSql = """
            SELECT T."team_name", C."Country_name", S."stadium_name"
            FROM "Team" T
            JOIN "Country" C ON C."Country_no" = T."country_no"
            JOIN "Stadium" S ON S."stadium_no" = T."stadium_no"
            WHERE T."team_no" = @id;
            """;

        await using (var command = new NpgsqlCommand(teamSql, connection))
        {
            command.Parameters.AddWithValue("id", id);
            await using var reader = await command.ExecuteReaderAsync();
            if (!await reader.ReadAsync())
                return NotFound();

            model.TeamName = reader.GetString(0);
            model.CountryName = reader.GetString(1);
            model.StadiumName = reader.GetString(2);
        }

        const string seasonsSql = """
            SELECT S."season_no", S."season_name", S."is_finalized"
            FROM "SeasonTeam" ST
            JOIN "Season" S ON S."season_no" = ST."season_no"
            WHERE ST."team_no" = @teamNo
            ORDER BY S."season_no" DESC;
            """;

        await using (var command = new NpgsqlCommand(seasonsSql, connection))
        {
            command.Parameters.AddWithValue("teamNo", id);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.Seasons.Add(new SeasonOption
                {
                    SeasonNo = reader.GetInt32(0),
                    SeasonName = reader.GetString(1),
                    IsFinalized = reader.GetBoolean(2)
                });
            }
        }

        if (model.Seasons.Count > 0)
        {
            var selectedSeason = model.Seasons.FirstOrDefault(s => s.SeasonNo == seasonNo)
                ?? model.Seasons[0];
            model.SelectedSeasonNo = selectedSeason.SeasonNo;
        }

        if (model.SelectedSeasonNo.HasValue)
        {
            const string playersSql = """
                SELECT
                    TP."person_no",
                    PE."first_name",
                    PE."last_name",
                    C."Country_name",
                    POS."position_name",
                    TP."shirt_number",
                    TP."height_cm",
                    PE."date_of_birth",
                    COALESCE((
                        SELECT SUM(MP."goals")
                        FROM "MatchPlayer" MP
                        WHERE MP."person_no" = TP."person_no"
                          AND MP."season_no" = @seasonNo
                          AND MP."team_no" = @teamNo
                    ), 0),
                    COALESCE((
                        SELECT SUM(MP."assists")
                        FROM "MatchPlayer" MP
                        WHERE MP."person_no" = TP."person_no"
                          AND MP."season_no" = @seasonNo
                          AND MP."team_no" = @teamNo
                    ), 0)
                FROM public."getTeamPlayers"(@seasonNo, @teamNo) TP
                JOIN "Person" PE ON PE."person_no" = TP."person_no"
                JOIN "Position" POS ON POS."position_no" = TP."position_no"
                JOIN "Country" C ON C."Country_no" = PE."nationality_no"
                ORDER BY TP."shirt_number";
                """;

            await using var command = new NpgsqlCommand(playersSql, connection);
            command.Parameters.AddWithValue("seasonNo", model.SelectedSeasonNo.Value);
            command.Parameters.AddWithValue("teamNo", id);

            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.Players.Add(new SquadPlayer
                {
                    PersonNo = reader.GetInt32(0),
                    FirstName = reader.GetString(1),
                    LastName = reader.GetString(2),
                    Nationality = reader.GetString(3),
                    PositionName = reader.GetString(4),
                    ShirtNumber = reader.GetInt16(5),
                    HeightCm = reader.IsDBNull(6) ? null : reader.GetInt16(6),
                    DateOfBirth = reader.IsDBNull(7) ? null : reader.GetDateTime(7),
                    SeasonGoals = Convert.ToInt32(reader.GetInt64(8)),
                    SeasonAssists = Convert.ToInt32(reader.GetInt64(9))
                });
            }
        }

        return View(model);
    }
}
