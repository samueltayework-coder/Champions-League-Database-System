using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class StatsController : Controller
{
    private readonly Database _database;

    public StatsController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index(int? seasonNo)
    {
        var model = new StatsDashboardViewModel { SelectedSeasonNo = seasonNo };

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // Seasons dropdown
        const string seasonsSql = """SELECT "season_no", "season_name", "is_finalized" FROM "Season" ORDER BY "season_no" DESC;""";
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

        object seasonParam = seasonNo.HasValue && seasonNo.Value > 0 ? seasonNo.Value : DBNull.Value;

        // Top Scorers (excluding Own-goals)
        const string scorersSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                POS."position_name",
                COALESCE(MAX(T."team_name"), 'Unassigned'),
                COUNT(*) AS total_goals,
                COUNT(*) FILTER (WHERE G."goal_type" = 'Normal'),
                COUNT(*) FILTER (WHERE G."goal_type" = 'Penalty'),
                COUNT(*) FILTER (WHERE G."goal_type" = 'Set-piece'),
                (SELECT COUNT(*) FROM "MatchPlayer" MP2 JOIN "Match" M2 ON M2."match_no" = MP2."match_no"
                 WHERE MP2."person_no" = PE."person_no" AND (@s IS NULL OR M2."season_no" = @s))
            FROM "Goal" G
            JOIN "Match" M ON M."match_no" = G."match_no"
            JOIN "Person" PE ON PE."person_no" = G."person_no"
            JOIN "Player" P ON P."person_no" = PE."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = G."match_no" AND MP."person_no" = G."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE G."goal_type" <> 'Own-goal'
              AND (@s IS NULL OR M."season_no" = @s)
            GROUP BY PE."person_no", PE."first_name", PE."last_name", C."Country_name", POS."position_name"
            ORDER BY total_goals DESC, PE."last_name"
            LIMIT 15;
            """;

        await using (var cmd = new NpgsqlCommand(scorersSql, connection))
        {
            cmd.Parameters.Add(new NpgsqlParameter("s", NpgsqlTypes.NpgsqlDbType.Integer) { Value = seasonParam });
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.TopScorers.Add(new TopScorerRow
                {
                    PersonNo = r.GetInt32(0),
                    PlayerName = r.GetString(1),
                    Nationality = r.GetString(2),
                    PositionName = r.GetString(3),
                    TeamName = r.GetString(4),
                    TotalGoals = Convert.ToInt32(r.GetInt64(5)),
                    NormalGoals = Convert.ToInt32(r.GetInt64(6)),
                    PenaltyGoals = Convert.ToInt32(r.GetInt64(7)),
                    SetPieceGoals = Convert.ToInt32(r.GetInt64(8)),
                    MatchesPlayed = Convert.ToInt32(r.GetInt64(9))
                });
            }
        }

        // Top Assisters
        const string assistersSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                COALESCE((
                    SELECT T."team_name" FROM "SeasonPlayer" SP
                    JOIN "Team" T ON T."team_no" = SP."team_no"
                    WHERE SP."person_no" = PE."person_no"
                    ORDER BY SP."season_no" DESC LIMIT 1
                ), 'Unassigned'),
                COUNT(*) AS total_assists,
                (SELECT COUNT(*) FROM "MatchPlayer" MP2 JOIN "Match" M2 ON M2."match_no" = MP2."match_no"
                 WHERE MP2."person_no" = PE."person_no" AND (@s IS NULL OR M2."season_no" = @s))
            FROM "Goal" G
            JOIN "Match" M ON M."match_no" = G."match_no"
            JOIN "Person" PE ON PE."person_no" = G."assist_person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE G."assist_person_no" IS NOT NULL
              AND (@s IS NULL OR M."season_no" = @s)
            GROUP BY PE."person_no", PE."first_name", PE."last_name", C."Country_name"
            ORDER BY total_assists DESC, PE."last_name"
            LIMIT 15;
            """;

        await using (var cmd = new NpgsqlCommand(assistersSql, connection))
        {
            cmd.Parameters.Add(new NpgsqlParameter("s", NpgsqlTypes.NpgsqlDbType.Integer) { Value = seasonParam });
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.TopAssisters.Add(new TopAssisterRow
                {
                    PersonNo = r.GetInt32(0),
                    PlayerName = r.GetString(1),
                    Nationality = r.GetString(2),
                    TeamName = r.GetString(3),
                    TotalAssists = Convert.ToInt32(r.GetInt64(4)),
                    MatchesPlayed = Convert.ToInt32(r.GetInt64(5))
                });
            }
        }

        // Discipline leaderboard
        const string discSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                MAX(T."team_name"),
                COUNT(*) FILTER (WHERE CA."card_type" = 'Yellow') AS yellows,
                COUNT(*) FILTER (WHERE CA."card_type" = 'Red') AS reds
            FROM "Card" CA
            JOIN "Match" M ON M."match_no" = CA."match_no"
            JOIN "Person" PE ON PE."person_no" = CA."person_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = CA."match_no" AND MP."person_no" = CA."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE (@s IS NULL OR M."season_no" = @s)
            GROUP BY PE."person_no", PE."first_name", PE."last_name"
            ORDER BY reds DESC, yellows DESC, PE."last_name"
            LIMIT 15;
            """;

        await using (var cmd = new NpgsqlCommand(discSql, connection))
        {
            cmd.Parameters.Add(new NpgsqlParameter("s", NpgsqlTypes.NpgsqlDbType.Integer) { Value = seasonParam });
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.DisciplineLeaderboard.Add(new DisciplineRow
                {
                    PersonNo = r.GetInt32(0),
                    PlayerName = r.GetString(1),
                    TeamName = r.GetString(2),
                    YellowCards = Convert.ToInt32(r.GetInt64(3)),
                    RedCards = Convert.ToInt32(r.GetInt64(4))
                });
            }
        }

        return View(model);
    }

    public async Task<IActionResult> Cards(int? seasonNo, string? cardType)
    {
        var cards = new List<CardLogRow>();
        var seasons = new List<SeasonOption>();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string seasonsSql = """SELECT "season_no", "season_name", "is_finalized" FROM "Season" ORDER BY "season_no" DESC;""";
        await using (var cmd = new NpgsqlCommand(seasonsSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                seasons.Add(new SeasonOption { SeasonNo = r.GetInt32(0), SeasonName = r.GetString(1), IsFinalized = r.GetBoolean(2) });
        }

        const string sql = """
            SELECT
                CA."card_no", CA."match_no",
                HT."team_name" || ' vs ' || AT."team_name",
                SE."season_name",
                CA."person_no",
                PE."first_name" || ' ' || PE."last_name",
                T."team_name",
                CA."card_minute",
                CA."card_type"
            FROM "Card" CA
            JOIN "Match" M ON M."match_no" = CA."match_no"
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Person" PE ON PE."person_no" = CA."person_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = CA."match_no" AND MP."person_no" = CA."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE (@s IS NULL OR M."season_no" = @s)
              AND (@ct IS NULL OR CA."card_type" = @ct)
            ORDER BY M."match_datetime" DESC, CA."card_minute";
            """;

        await using (var cmd = new NpgsqlCommand(sql, connection))
        {
            cmd.Parameters.Add(new NpgsqlParameter("s", NpgsqlTypes.NpgsqlDbType.Integer)
            {
                Value = seasonNo.HasValue && seasonNo.Value > 0 ? seasonNo.Value : DBNull.Value
            });
            cmd.Parameters.Add(new NpgsqlParameter("ct", NpgsqlTypes.NpgsqlDbType.Text)
            {
                Value = string.IsNullOrWhiteSpace(cardType) ? DBNull.Value : cardType
            });
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                cards.Add(new CardLogRow
                {
                    CardNo = r.GetInt32(0),
                    MatchNo = r.GetInt32(1),
                    MatchLabel = r.GetString(2),
                    SeasonName = r.GetString(3),
                    PersonNo = r.GetInt32(4),
                    PlayerName = r.GetString(5),
                    TeamName = r.GetString(6),
                    CardMinute = r.GetInt16(7),
                    CardType = r.GetString(8)
                });
            }
        }

        ViewBag.Seasons = seasons;
        ViewBag.SelectedSeasonNo = seasonNo;
        ViewBag.SelectedCardType = cardType;
        return View(cards);
    }
}
