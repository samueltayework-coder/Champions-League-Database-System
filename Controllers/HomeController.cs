using System.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class HomeController : Controller
{
    private readonly Database _database;
    private readonly TicketPriceService _priceService;

    public HomeController(Database database, TicketPriceService priceService)
    {
        _database = database;
        _priceService = priceService;
    }

    public async Task<IActionResult> Index()
    {
        var model = new HomeViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // Active season (latest with matches, or latest season)
        const string seasonSql = """
            SELECT S."season_no", S."season_name"
            FROM "Season" S
            ORDER BY (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no") DESC, S."season_no" DESC
            LIMIT 1;
            """;
        await using (var cmd = new NpgsqlCommand(seasonSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            if (await r.ReadAsync())
            {
                model.ActiveSeasonNo = r.GetInt32(0);
                model.ActiveSeasonName = r.GetString(1);
            }
        }

        // Recent played results (latest 6)
        const string recentSql = """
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
            WHERE M."season_no" = @s AND M."is_played" = TRUE
            ORDER BY M."match_datetime" DESC, M."match_no" DESC
            LIMIT 6;
            """;

        await using (var cmd = new NpgsqlCommand(recentSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.ActiveSeasonNo);
            await using var reader = await cmd.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.RecentResults.Add(ReadMatchSummary(reader));
            }
        }

        // Upcoming fixtures (nearest 6 in the future)
        const string upcomingSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                0::bigint, 0::bigint,
                COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = M."match_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            WHERE M."season_no" = @s AND M."is_played" = FALSE AND M."match_datetime" > NOW()
            ORDER BY M."match_datetime" ASC, M."match_no" ASC
            LIMIT 6;
            """;

        await using (var cmd = new NpgsqlCommand(upcomingSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.ActiveSeasonNo);
            await using var reader = await cmd.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.UpcomingFixtures.Add(ReadMatchSummary(reader));
            }
        }

        model.FeaturedUpcomingMatch = model.UpcomingFixtures.FirstOrDefault();
        model.TickerMatches.AddRange(model.RecentResults.Take(4));
        model.TickerMatches.AddRange(model.UpcomingFixtures.Take(4));

        // Top 8 Standings for active season
        const string standingsSql = """
            WITH match_scores AS (
                SELECT
                    M."match_no", M."home_team_no", M."away_team_no",
                    COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."home_team_no"), 0) AS hg,
                    COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = M."match_no" AND G."team_no" = M."away_team_no"), 0) AS ag
                FROM "Match" M
                WHERE M."season_no" = @s AND M."is_played" = TRUE
            ),
            team_games AS (
                SELECT home_team_no AS team_no, hg AS gf, ag AS ga FROM match_scores
                UNION ALL
                SELECT away_team_no AS team_no, ag AS gf, hg AS ga FROM match_scores
            )
            SELECT
                T."team_no", T."team_name", C."Country_name",
                COUNT(*) AS played,
                COUNT(*) FILTER (WHERE tg.gf > tg.ga) AS wins,
                COUNT(*) FILTER (WHERE tg.gf = tg.ga) AS draws,
                COUNT(*) FILTER (WHERE tg.gf < tg.ga) AS losses,
                SUM(tg.gf) AS gf,
                SUM(tg.ga) AS ga
            FROM team_games tg
            JOIN "Team" T ON T."team_no" = tg.team_no
            JOIN "Country" C ON C."Country_no" = T."country_no"
            GROUP BY T."team_no", T."team_name", C."Country_name"
            ORDER BY (COUNT(*) FILTER (WHERE tg.gf > tg.ga) * 3 + COUNT(*) FILTER (WHERE tg.gf = tg.ga)) DESC,
                     (SUM(tg.gf) - SUM(tg.ga)) DESC,
                     SUM(tg.gf) DESC,
                     T."team_name"
            LIMIT 8;
            """;

        await using (var cmd = new NpgsqlCommand(standingsSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.ActiveSeasonNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.TopStandings.Add(new StandingRow
                {
                    TeamNo = r.GetInt32(0),
                    TeamName = r.GetString(1),
                    CountryName = r.GetString(2),
                    Played = Convert.ToInt32(r.GetInt64(3)),
                    Wins = Convert.ToInt32(r.GetInt64(4)),
                    Draws = Convert.ToInt32(r.GetInt64(5)),
                    Losses = Convert.ToInt32(r.GetInt64(6)),
                    GoalsFor = Convert.ToInt32(r.GetInt64(7)),
                    GoalsAgainst = Convert.ToInt32(r.GetInt64(8))
                });
            }
        }

        // Top 5 Scorers
        const string topScorersSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                POS."position_name",
                COALESCE(MAX(T."team_name"), 'Unassigned'),
                COUNT(*) FILTER (WHERE G."goal_type" <> 'Own-goal') AS total_goals,
                (SELECT COUNT(*) FROM "MatchPlayer" MP2 WHERE MP2."person_no" = PE."person_no" AND MP2."season_no" = @s)
            FROM "Goal" G
            JOIN "Match" M ON M."match_no" = G."match_no"
            JOIN "Person" PE ON PE."person_no" = G."person_no"
            JOIN "Player" P ON P."person_no" = PE."person_no"
            JOIN "Position" POS ON POS."position_no" = P."position_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            JOIN "MatchPlayer" MP ON MP."match_no" = G."match_no" AND MP."person_no" = G."person_no"
            JOIN "Team" T ON T."team_no" = MP."team_no"
            WHERE M."season_no" = @s AND G."goal_type" <> 'Own-goal'
            GROUP BY PE."person_no", PE."first_name", PE."last_name", C."Country_name", POS."position_name"
            ORDER BY total_goals DESC, PE."last_name"
            LIMIT 5;
            """;

        await using (var cmd = new NpgsqlCommand(topScorersSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.ActiveSeasonNo);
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
                    MatchesPlayed = Convert.ToInt32(r.GetInt64(6))
                });
            }
        }

        // Top 5 Assisters
        const string topAssistersSql = """
            SELECT
                PE."person_no",
                PE."first_name" || ' ' || PE."last_name",
                C."Country_name",
                COALESCE((
                    SELECT T."team_name" FROM "SeasonPlayer" SP
                    JOIN "Team" T ON T."team_no" = SP."team_no"
                    WHERE SP."person_no" = PE."person_no" AND SP."season_no" = @s
                    LIMIT 1
                ), 'Unassigned'),
                COUNT(*) AS total_assists,
                (SELECT COUNT(*) FROM "MatchPlayer" MP2 WHERE MP2."person_no" = PE."person_no" AND MP2."season_no" = @s)
            FROM "Goal" G
            JOIN "Match" M ON M."match_no" = G."match_no"
            JOIN "Person" PE ON PE."person_no" = G."assist_person_no"
            JOIN "Country" C ON C."Country_no" = PE."nationality_no"
            WHERE M."season_no" = @s AND G."assist_person_no" IS NOT NULL
            GROUP BY PE."person_no", PE."first_name", PE."last_name", C."Country_name"
            ORDER BY total_assists DESC, PE."last_name"
            LIMIT 5;
            """;

        await using (var cmd = new NpgsqlCommand(topAssistersSql, connection))
        {
            cmd.Parameters.AddWithValue("s", model.ActiveSeasonNo);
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

        return View(model);
    }

    private MatchSummaryItem ReadMatchSummary(NpgsqlDataReader r)
    {
        var matchNo = r.GetInt32(0);
        var stageName = r.GetString(4);
        return new MatchSummaryItem
        {
            MatchNo = matchNo,
            SeasonNo = r.GetInt32(1),
            SeasonName = r.GetString(2),
            StageNo = r.GetInt32(3),
            StageName = stageName,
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
            TicketPrice = _priceService.GetPrice(matchNo, stageName)
        };
    }

    public IActionResult Privacy()
    {
        return View();
    }

    [ResponseCache(Duration = 0, Location = ResponseCacheLocation.None, NoStore = true)]
    public IActionResult Error()
    {
        return View(new ErrorViewModel { RequestId = Activity.Current?.Id ?? HttpContext.TraceIdentifier });
    }
}
