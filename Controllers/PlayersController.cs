using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class PlayersController : Controller
{
    private readonly Database _database;

    public PlayersController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index(string? search, int? positionNo)
    {
        var model = new PlayersDirectoryViewModel
        {
            Search = search,
            PositionNo = positionNo
        };

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // Positions
        const string posSql = """SELECT "position_no", "position_name" FROM "Position" ORDER BY "position_no";""";
        await using (var cmd = new NpgsqlCommand(posSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Positions.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });
        }

        const string playersSql = """
            SELECT
                PE."person_no",
                PE."first_name",
                PE."last_name",
                C."Country_name",
                POS."position_name",
                P."height_cm",
                (
                    SELECT T."team_name"
                    FROM "SeasonPlayer" SP
                    JOIN "Team" T ON T."team_no" = SP."team_no"
                    WHERE SP."person_no" = PE."person_no"
                    ORDER BY SP."season_no" DESC
                    LIMIT 1
                ),
                (
                    SELECT SP."team_no"
                    FROM "SeasonPlayer" SP
                    WHERE SP."person_no" = PE."person_no"
                    ORDER BY SP."season_no" DESC
                    LIMIT 1
                ),
                COALESCE((SELECT SUM(MP."goals") FROM "MatchPlayer" MP WHERE MP."person_no" = PE."person_no"), 0),
                COALESCE((SELECT SUM(MP."assists") FROM "MatchPlayer" MP WHERE MP."person_no" = PE."person_no"), 0),
                (SELECT COUNT(*) FROM "MatchPlayer" MP WHERE MP."person_no" = PE."person_no")
            FROM "Player" P
            JOIN "Person" PE ON PE."person_no" = P."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE (@search IS NULL OR (PE."first_name" || ' ' || PE."last_name") ILIKE '%' || @search || '%' OR C."Country_name" ILIKE '%' || @search || '%')
              AND (@positionNo IS NULL OR P."position_no" = @positionNo)
            ORDER BY PE."last_name", PE."first_name";
            """;

        await using (var cmd = new NpgsqlCommand(playersSql, connection))
        {
            cmd.Parameters.Add(new NpgsqlParameter("search", NpgsqlTypes.NpgsqlDbType.Text)
            {
                Value = string.IsNullOrWhiteSpace(search) ? DBNull.Value : search
            });
            cmd.Parameters.Add(new NpgsqlParameter("positionNo", NpgsqlTypes.NpgsqlDbType.Integer)
            {
                Value = positionNo.HasValue ? positionNo.Value : DBNull.Value
            });

            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Players.Add(new PlayerListItem
                {
                    PersonNo = r.GetInt32(0),
                    FirstName = r.GetString(1),
                    LastName = r.GetString(2),
                    Nationality = r.GetString(3),
                    PositionName = r.GetString(4),
                    HeightCm = r.GetInt16(5),
                    CurrentTeamName = r.IsDBNull(6) ? null : r.GetString(6),
                    CurrentTeamNo = r.IsDBNull(7) ? null : r.GetInt32(7),
                    TotalGoals = Convert.ToInt32(r.GetInt64(8)),
                    TotalAssists = Convert.ToInt32(r.GetInt64(9)),
                    MatchesPlayed = Convert.ToInt32(r.GetInt64(10))
                });
            }
        }

        return View(model);
    }

    public async Task<IActionResult> Details(int id)
    {
        PlayerProfileViewModel? model = null;

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string playerSql = """
            SELECT
                PE."person_no",
                PE."first_name",
                PE."last_name",
                C."Country_name",
                PE."date_of_birth",
                POS."position_name",
                P."height_cm"
            FROM "Person" PE
            JOIN "Player" P ON P."person_no" = PE."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE PE."person_no" = @personNo;
            """;

        await using (var command = new NpgsqlCommand(playerSql, connection))
        {
            command.Parameters.AddWithValue("personNo", id);
            await using var reader = await command.ExecuteReaderAsync();

            if (await reader.ReadAsync())
            {
                model = new PlayerProfileViewModel
                {
                    PersonNo = reader.GetInt32(0),
                    FirstName = reader.GetString(1),
                    LastName = reader.GetString(2),
                    Nationality = reader.GetString(3),
                    DateOfBirth = reader.IsDBNull(4) ? null : reader.GetDateTime(4),
                    PositionName = reader.GetString(5),
                    HeightCm = reader.IsDBNull(6) ? null : reader.GetInt16(6)
                };
            }
        }

        if (model == null)
            return NotFound();

        // Career totals
        const string totalsSql = """
            SELECT
                COUNT(*),
                COALESCE(SUM("minutes_played"), 0),
                COALESCE(SUM("goals"), 0),
                COALESCE(SUM("assists"), 0),
                (SELECT COUNT(*) FROM "Card" WHERE "person_no" = @personNo AND "card_type" = 'Yellow'),
                (SELECT COUNT(*) FROM "Card" WHERE "person_no" = @personNo AND "card_type" = 'Red')
            FROM "MatchPlayer"
            WHERE "person_no" = @personNo;
            """;

        await using (var cmd = new NpgsqlCommand(totalsSql, connection))
        {
            cmd.Parameters.AddWithValue("personNo", id);
            await using var r = await cmd.ExecuteReaderAsync();
            if (await r.ReadAsync())
            {
                model.TotalAppearances = Convert.ToInt32(r.GetInt64(0));
                model.TotalMinutes = Convert.ToInt32(r.GetInt64(1));
                model.TotalGoals = Convert.ToInt32(r.GetInt64(2));
                model.TotalAssists = Convert.ToInt32(r.GetInt64(3));
                model.YellowCards = Convert.ToInt32(r.GetInt64(4));
                model.RedCards = Convert.ToInt32(r.GetInt64(5));
            }
        }

        // Season history
        const string historySql = """
            SELECT
                S."season_no",
                S."season_name",
                T."team_no",
                T."team_name",
                SP."shirt_number"
            FROM "SeasonPlayer" SP
            JOIN "Season" S ON S."season_no" = SP."season_no"
            JOIN "Team" T ON T."team_no" = SP."team_no"
            WHERE SP."person_no" = @personNo
            ORDER BY S."season_no" DESC;
            """;

        await using (var command = new NpgsqlCommand(historySql, connection))
        {
            command.Parameters.AddWithValue("personNo", id);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.SeasonHistory.Add(new PlayerSeasonHistory
                {
                    SeasonNo = reader.GetInt32(0),
                    SeasonName = reader.GetString(1),
                    TeamNo = reader.GetInt32(2),
                    TeamName = reader.GetString(3),
                    ShirtNumber = reader.GetInt16(4)
                });
            }
        }

        // Match-by-match log
        const string logsSql = """
            SELECT
                M."match_no",
                M."match_datetime",
                SE."season_name",
                STG."stage_name",
                HT."team_name",
                AT."team_name",
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."home_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."away_team_no"), 0),
                MP."is_starter",
                MP."minutes_played",
                MP."goals",
                MP."assists"
            FROM "MatchPlayer" MP
            JOIN "Match" M ON M."match_no" = MP."match_no"
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            WHERE MP."person_no" = @personNo
            ORDER BY M."match_datetime" DESC;
            """;

        await using (var cmd = new NpgsqlCommand(logsSql, connection))
        {
            cmd.Parameters.AddWithValue("personNo", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.MatchLogs.Add(new PlayerMatchLogItem
                {
                    MatchNo = r.GetInt32(0),
                    MatchDatetime = r.GetDateTime(1),
                    SeasonName = r.GetString(2),
                    StageName = r.GetString(3),
                    HomeTeamName = r.GetString(4),
                    AwayTeamName = r.GetString(5),
                    HomeGoals = Convert.ToInt32(r.GetInt64(6)),
                    AwayGoals = Convert.ToInt32(r.GetInt64(7)),
                    IsStarter = r.GetBoolean(8),
                    MinutesPlayed = r.GetInt16(9),
                    Goals = r.GetInt16(10),
                    Assists = r.GetInt16(11)
                });
            }
        }

        return View(model);
    }
}
