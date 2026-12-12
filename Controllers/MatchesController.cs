using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class MatchesController : Controller
{
    private readonly Database _database;

    public MatchesController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index(int? seasonNo, int? stageNo, string status = "played")
    {
        var model = new MatchesIndexViewModel
        {
            SelectedSeasonNo = seasonNo,
            SelectedStageNo = stageNo,
            StatusFilter = status
        };

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // Seasons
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

        // Stages
        const string stagesSql = """SELECT "stage_no", "stage_name" FROM "Stage" ORDER BY "stage_no";""";
        await using (var cmd = new NpgsqlCommand(stagesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Stages.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });
        }

        // Default to latest season that has matches (or latest season if none have matches yet)
        if (!seasonNo.HasValue && model.Seasons.Count > 0)
        {
            const string activeSeasonSql = """
                SELECT "season_no" FROM "Match"
                GROUP BY "season_no"
                ORDER BY "season_no" DESC
                LIMIT 1;
                """;
            await using var activeCmd = new NpgsqlCommand(activeSeasonSql, connection);
            var activeSeasonObj = await activeCmd.ExecuteScalarAsync();
            model.SelectedSeasonNo = activeSeasonObj != null
                ? Convert.ToInt32(activeSeasonObj)
                : model.Seasons[0].SeasonNo;
        }

        if (model.SelectedSeasonNo.HasValue && model.SelectedSeasonNo.Value > 0)
        {
            // Use PostgreSQL function public."getSeasonMatches"(seasonNo)
            const string sql = """
                SELECT
                    GM."match_no",
                    M."season_no",
                    SE."season_name",
                    M."stage_no",
                    GM."stage_name",
                    M."home_team_no",
                    GM."home_team",
                    M."away_team_no",
                    GM."away_team",
                    M."stadium_no",
                    GM."stadium_name",
                    STD."capacity",
                    GM."match_datetime",
                    GM."is_played",
                    COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = GM."match_no" AND G."team_no" = M."home_team_no"), 0),
                    COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = GM."match_no" AND G."team_no" = M."away_team_no"), 0),
                    COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = GM."match_no"), 0)
                FROM public."getSeasonMatches"(@seasonNo) GM
                JOIN "Match" M ON M."match_no" = GM."match_no"
                JOIN "Season" SE ON SE."season_no" = M."season_no"
                JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
                WHERE (@stageNo IS NULL OR M."stage_no" = @stageNo)
                  AND (@status = 'all' OR (@status = 'played' AND GM."is_played" = TRUE) OR (@status = 'upcoming' AND GM."is_played" = FALSE))
                ORDER BY
                    CASE WHEN @status = 'upcoming' THEN EXTRACT(EPOCH FROM GM."match_datetime") ELSE -EXTRACT(EPOCH FROM GM."match_datetime") END ASC,
                    GM."match_no" DESC;
                """;

            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.AddWithValue("seasonNo", model.SelectedSeasonNo.Value);
            cmd.Parameters.Add(new NpgsqlParameter("stageNo", NpgsqlTypes.NpgsqlDbType.Integer)
            {
                Value = stageNo.HasValue ? stageNo.Value : DBNull.Value
            });
            cmd.Parameters.AddWithValue("status", status);

            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Matches.Add(ReadMatchSummary(r));
            }
        }
        else
        {
            const string sql = """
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
                WHERE (@stageNo IS NULL OR M."stage_no" = @stageNo)
                  AND (@status = 'all' OR (@status = 'played' AND M."is_played" = TRUE) OR (@status = 'upcoming' AND M."is_played" = FALSE))
                ORDER BY
                    CASE WHEN @status = 'upcoming' THEN EXTRACT(EPOCH FROM M."match_datetime") ELSE -EXTRACT(EPOCH FROM M."match_datetime") END ASC,
                    M."match_no" DESC;
                """;

            await using var cmd = new NpgsqlCommand(sql, connection);
            cmd.Parameters.Add(new NpgsqlParameter("stageNo", NpgsqlTypes.NpgsqlDbType.Integer)
            {
                Value = stageNo.HasValue ? stageNo.Value : DBNull.Value
            });
            cmd.Parameters.AddWithValue("status", status);

            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Matches.Add(ReadMatchSummary(r));
            }
        }

        return View(model);
    }

    public async Task<IActionResult> Details(int id)
    {
        var model = new MatchCenterViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // 1. Match Header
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
            WHERE M."match_no" = @matchNo;
            """;

        await using (var cmd = new NpgsqlCommand(matchSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", id);
            await using var r = await cmd.ExecuteReaderAsync();
            if (!await r.ReadAsync())
                return NotFound();

            model.Match = ReadMatchSummary(r);
        }

        // 2. Match Lineup using PostgreSQL function public."getMatchLineup"(matchNo)
        const string lineupSql = """
            SELECT
                L."person_no",
                PE."first_name" || ' ' || PE."last_name",
                POS."position_name",
                COALESCE(SP."shirt_number", 0::smallint),
                L."team_no",
                T."team_name",
                L."is_starter",
                L."minutes_played",
                L."goals",
                L."assists"
            FROM public."getMatchLineup"(@matchNo) L
            JOIN "Person" PE ON PE."person_no" = L."person_no"
            JOIN "Player" P ON P."person_no" = L."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Team" T ON T."team_no" = L."team_no"
            LEFT JOIN "SeasonPlayer" SP
                ON SP."season_no" = @seasonNo
               AND SP."team_no" = L."team_no"
               AND SP."person_no" = L."person_no"
            ORDER BY L."team_no", L."is_starter" DESC, SP."shirt_number";
            """;

        await using (var cmd = new NpgsqlCommand(lineupSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", id);
            cmd.Parameters.AddWithValue("seasonNo", model.Match.SeasonNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                var item = new LineupPlayerItem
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
                };
                if (item.TeamNo == model.Match.HomeTeamNo) model.HomeLineup.Add(item);
                else model.AwayLineup.Add(item);
            }
        }

        // 3. Goals timeline
        const string goalsSql = """
            SELECT
                G."goal_no", G."match_no", G."team_no", T."team_name",
                G."person_no", PE."first_name" || ' ' || PE."last_name",
                G."goal_minute", G."goal_type",
                G."assist_person_no",
                CASE WHEN APE."person_no" IS NOT NULL THEN APE."first_name" || ' ' || APE."last_name" ELSE NULL END
            FROM "Goal" G
            JOIN "Team" T ON T."team_no" = G."team_no"
            JOIN "Person" PE ON PE."person_no" = G."person_no"
            LEFT JOIN "Person" APE ON APE."person_no" = G."assist_person_no"
            WHERE G."match_no" = @matchNo
            ORDER BY G."goal_minute", G."goal_no";
            """;

        await using (var cmd = new NpgsqlCommand(goalsSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", id);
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

        // 4. Cards timeline
        const string cardsSql = """
            SELECT
                CA."card_no", CA."match_no", CA."person_no",
                PE."first_name" || ' ' || PE."last_name",
                MP."team_no", T."team_name",
                CA."card_minute", CA."card_type"
            FROM "Card" CA
            JOIN "Person" PE ON PE."person_no" = CA."person_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = CA."match_no" AND MP."person_no" = CA."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE CA."match_no" = @matchNo
            ORDER BY CA."card_minute", CA."card_no";
            """;

        await using (var cmd = new NpgsqlCommand(cardsSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", id);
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

        // 5. Match Officials
        const string refSql = """
            SELECT
                MR."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                REF."referee_category",
                REF."fifa_since_year",
                MR."referee_role"
            FROM "MatchReferee" MR
            JOIN "Referee" REF ON REF."person_no" = MR."person_no"
            JOIN "Person" PE ON PE."person_no" = MR."person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE MR."match_no" = @matchNo
            ORDER BY MR."referee_role";
            """;

        await using (var cmd = new NpgsqlCommand(refSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.Referees.Add(new MatchRefereeItem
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

        return View(model);
    }

    private static MatchSummaryItem ReadMatchSummary(NpgsqlDataReader r) => new()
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
}
