using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class SeasonsController : Controller
{
    private readonly Database _database;

    public SeasonsController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index()
    {
        var seasons = new List<SeasonViewModel>();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string sql = """
            SELECT
                S."season_no",
                S."season_name",
                S."is_finalized",
                (SELECT COUNT(*) FROM "SeasonTeam" ST WHERE ST."season_no" = S."season_no"),
                (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no"),
                (SELECT COUNT(*) FROM "Match" M WHERE M."season_no" = S."season_no" AND M."is_played" = TRUE)
            FROM "Season" S
            ORDER BY S."season_no" DESC;
            """;

        await using var command = new NpgsqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync();

        while (await reader.ReadAsync())
        {
            seasons.Add(new SeasonViewModel
            {
                SeasonNo = reader.GetInt32(0),
                SeasonName = reader.GetString(1),
                IsFinalized = reader.GetBoolean(2),
                TeamCount = Convert.ToInt32(reader.GetInt64(3)),
                MatchCount = Convert.ToInt32(reader.GetInt64(4)),
                PlayedMatchCount = Convert.ToInt32(reader.GetInt64(5))
            });
        }

        return View(seasons);
    }

    public async Task<IActionResult> Details(int id)
    {
        SeasonDetailsViewModel? model = null;

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string seasonSql = """
            SELECT "season_no", "season_name", "is_finalized"
            FROM "Season"
            WHERE "season_no" = @seasonNo;
            """;

        await using (var command = new NpgsqlCommand(seasonSql, connection))
        {
            command.Parameters.AddWithValue("seasonNo", id);
            await using var reader = await command.ExecuteReaderAsync();
            if (await reader.ReadAsync())
            {
                model = new SeasonDetailsViewModel
                {
                    SeasonNo = reader.GetInt32(0),
                    SeasonName = reader.GetString(1),
                    IsFinalized = reader.GetBoolean(2)
                };
            }
        }

        if (model == null)
            return NotFound();

        // Use PostgreSQL function public."getSeasonTeams"(seasonNo)
        const string teamsSql = """
            SELECT
                GT."team_no",
                GT."team_name",
                C."Country_name",
                STD."stadium_name"
            FROM public."getSeasonTeams"(@seasonNo) GT
            JOIN "Team" T ON T."team_no" = GT."team_no"
            JOIN "Country" C ON C."Country_no" = T."country_no"
            JOIN "Stadium" STD ON STD."stadium_no" = T."stadium_no"
            ORDER BY GT."team_name";
            """;

        await using (var command = new NpgsqlCommand(teamsSql, connection))
        {
            command.Parameters.AddWithValue("seasonNo", id);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.Teams.Add(new SeasonTeamViewModel
                {
                    TeamNo = reader.GetInt32(0),
                    TeamName = reader.GetString(1),
                    CountryName = reader.GetString(2),
                    StadiumName = reader.GetString(3)
                });
            }
        }

        // Use PostgreSQL function public."getSeasonMatches"(seasonNo)
        const string matchesSql = """
            SELECT
                GM."match_no",
                M."season_no",
                @seasonName,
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
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            ORDER BY GM."match_datetime" DESC;
            """;

        await using (var command = new NpgsqlCommand(matchesSql, connection))
        {
            command.Parameters.AddWithValue("seasonNo", id);
            command.Parameters.AddWithValue("seasonName", model.SeasonName);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                model.Matches.Add(new MatchSummaryItem
                {
                    MatchNo = reader.GetInt32(0),
                    SeasonNo = reader.GetInt32(1),
                    SeasonName = reader.GetString(2),
                    StageNo = reader.GetInt32(3),
                    StageName = reader.GetString(4),
                    HomeTeamNo = reader.GetInt32(5),
                    HomeTeamName = reader.GetString(6),
                    AwayTeamNo = reader.GetInt32(7),
                    AwayTeamName = reader.GetString(8),
                    StadiumNo = reader.GetInt32(9),
                    StadiumName = reader.GetString(10),
                    StadiumCapacity = reader.GetInt32(11),
                    MatchDatetime = reader.GetDateTime(12),
                    IsPlayed = reader.GetBoolean(13),
                    HomeGoals = Convert.ToInt32(reader.GetInt64(14)),
                    AwayGoals = Convert.ToInt32(reader.GetInt64(15)),
                    TicketsSold = Convert.ToInt32(reader.GetInt64(16))
                });
            }
        }

        // Compute League Standings for this season from played matches
        var standingsMap = model.Teams.ToDictionary(
            t => t.TeamNo,
            t => new StandingRow { TeamNo = t.TeamNo, TeamName = t.TeamName, CountryName = t.CountryName }
        );

        foreach (var m in model.Matches.Where(x => x.IsPlayed))
        {
            if (standingsMap.TryGetValue(m.HomeTeamNo, out var home))
            {
                home.Played++;
                home.GoalsFor += m.HomeGoals;
                home.GoalsAgainst += m.AwayGoals;
                if (m.HomeGoals > m.AwayGoals) home.Wins++;
                else if (m.HomeGoals == m.AwayGoals) home.Draws++;
                else home.Losses++;
            }
            if (standingsMap.TryGetValue(m.AwayTeamNo, out var away))
            {
                away.Played++;
                away.GoalsFor += m.AwayGoals;
                away.GoalsAgainst += m.HomeGoals;
                if (m.AwayGoals > m.HomeGoals) away.Wins++;
                else if (m.AwayGoals == m.HomeGoals) away.Draws++;
                else away.Losses++;
            }
        }

        model.Standings = standingsMap.Values
            .OrderByDescending(s => s.Points)
            .ThenByDescending(s => s.GoalDifference)
            .ThenByDescending(s => s.GoalsFor)
            .ThenBy(s => s.TeamName)
            .ToList();

        // Country quotas status
        const string quotasSql = """
            SELECT
                Q."Country_no",
                C."Country_name",
                Q."quota",
                (
                    SELECT COUNT(*)
                    FROM "SeasonTeam" ST
                    JOIN "Team" T ON T."team_no" = ST."team_no"
                    WHERE ST."season_no" = Q."season_no"
                      AND T."country_no" = Q."Country_no"
                )
            FROM "SeasonCountryQuota" Q
            JOIN "Country" C ON C."Country_no" = Q."Country_no"
            WHERE Q."season_no" = @seasonNo
            ORDER BY Q."quota" DESC, C."Country_name";
            """;

        await using (var cmd = new NpgsqlCommand(quotasSql, connection))
        {
            cmd.Parameters.AddWithValue("seasonNo", id);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                model.CountryQuotas.Add(new CountryQuotaStatusItem
                {
                    CountryNo = r.GetInt32(0),
                    CountryName = r.GetString(1),
                    RequiredQuota = r.GetInt16(2),
                    RegisteredTeams = Convert.ToInt32(r.GetInt64(3))
                });
            }
        }

        return View(model);
    }
}
