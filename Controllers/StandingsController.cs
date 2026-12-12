using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class StandingsController : Controller
{
    private readonly Database _database;

    public StandingsController(Database database)
    {
        _database = database;
    }

    public async Task<IActionResult> Index(int? seasonNo)
    {
        var model = new StandingsPageViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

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

        if (model.Seasons.Count == 0)
            return View(model);

        SeasonOption? selected = null;
        if (seasonNo.HasValue)
        {
            selected = model.Seasons.FirstOrDefault(s => s.SeasonNo == seasonNo.Value);
        }
        else
        {
            const string activeSeasonSql = """SELECT "season_no" FROM "Match" GROUP BY "season_no" ORDER BY "season_no" DESC LIMIT 1;""";
            await using var activeCmd = new NpgsqlCommand(activeSeasonSql, connection);
            var obj = await activeCmd.ExecuteScalarAsync();
            if (obj != null)
            {
                int activeNo = Convert.ToInt32(obj);
                selected = model.Seasons.FirstOrDefault(s => s.SeasonNo == activeNo);
            }
        }
        selected ??= model.Seasons[0];

        model.SelectedSeasonNo = selected.SeasonNo;
        model.SeasonName = selected.SeasonName;
        model.IsFinalized = selected.IsFinalized;

        // Fetch participating teams using PostgreSQL function getSeasonTeams
        var map = new Dictionary<int, StandingTableEntry>();
        const string teamsSql = """
            SELECT GT."team_no", GT."team_name", C."Country_name"
            FROM public."getSeasonTeams"(@s) GT
            JOIN "Team" T ON T."team_no" = GT."team_no"
            JOIN "Country" C ON C."Country_no" = T."country_no"
            ORDER BY GT."team_name";
            """;
        await using (var cmd = new NpgsqlCommand(teamsSql, connection))
        {
            cmd.Parameters.AddWithValue("s", selected.SeasonNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                int tno = r.GetInt32(0);
                map[tno] = new StandingTableEntry
                {
                    TeamNo = tno,
                    TeamName = r.GetString(1),
                    CountryName = r.GetString(2)
                };
            }
        }

        // Fetch played matches in chronological order using getSeasonMatches
        const string matchesSql = """
            SELECT
                M."home_team_no", M."away_team_no",
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = GM."match_no" AND G."team_no" = M."home_team_no"), 0),
                COALESCE((SELECT COUNT(*) FROM "Goal" G WHERE G."match_no" = GM."match_no" AND G."team_no" = M."away_team_no"), 0)
            FROM public."getSeasonMatches"(@s) GM
            JOIN "Match" M ON M."match_no" = GM."match_no"
            WHERE GM."is_played" = TRUE
            ORDER BY GM."match_datetime" ASC, GM."match_no" ASC;
            """;

        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        {
            cmd.Parameters.AddWithValue("s", selected.SeasonNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync())
            {
                int hNo = r.GetInt32(0);
                int aNo = r.GetInt32(1);
                int hg = Convert.ToInt32(r.GetInt64(2));
                int ag = Convert.ToInt32(r.GetInt64(3));

                if (map.TryGetValue(hNo, out var h))
                {
                    h.Played++;
                    h.GoalsFor += hg;
                    h.GoalsAgainst += ag;
                    if (hg > ag) { h.Wins++; h.Form.Add("W"); }
                    else if (hg == ag) { h.Draws++; h.Form.Add("D"); }
                    else { h.Losses++; h.Form.Add("L"); }
                }
                if (map.TryGetValue(aNo, out var a))
                {
                    a.Played++;
                    a.GoalsFor += ag;
                    a.GoalsAgainst += hg;
                    if (ag > hg) { a.Wins++; a.Form.Add("W"); }
                    else if (ag == hg) { a.Draws++; a.Form.Add("D"); }
                    else { a.Losses++; a.Form.Add("L"); }
                }
            }
        }

        foreach (var entry in map.Values)
        {
            if (entry.Form.Count > 5)
                entry.Form = entry.Form.Skip(entry.Form.Count - 5).ToList();
        }

        model.Rows = map.Values
            .OrderByDescending(s => s.Points)
            .ThenByDescending(s => s.GoalDifference)
            .ThenByDescending(s => s.GoalsFor)
            .ThenBy(s => s.TeamName)
            .ToList();

        return View(model);
    }
}
