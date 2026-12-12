namespace ChampionsLeague.Models;

public class StatsDashboardViewModel
{
    public int? SelectedSeasonNo { get; set; }
    public List<SeasonOption> Seasons { get; set; } = new();
    public int TotalPlayedMatches { get; set; }
    public int TotalGoals { get; set; }
    public int TotalYellowCards { get; set; }
    public int TotalRedCards { get; set; }
    public int TotalTicketsSold { get; set; }
    public decimal TotalTicketRevenue { get; set; }
    public double AvgGoalsPerMatch => TotalPlayedMatches > 0 ? Math.Round((double)TotalGoals / TotalPlayedMatches, 2) : 0;

    public List<TopScorerRow> TopScorers { get; set; } = new();
    public List<TopAssisterRow> TopAssisters { get; set; } = new();
    public List<DisciplineRow> DisciplineLeaderboard { get; set; } = new();
    public List<StandingRow> TeamStandings { get; set; } = new();
    public List<GoalLogRow> RecentGoals { get; set; } = new();
    public List<CardLogRow> RecentCards { get; set; } = new();
}

public class TopScorerRow
{
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string PositionName { get; set; } = string.Empty;
    public string TeamName { get; set; } = string.Empty;
    public int TotalGoals { get; set; }
    public int NormalGoals { get; set; }
    public int PenaltyGoals { get; set; }
    public int SetPieceGoals { get; set; }
    public int MatchesPlayed { get; set; }
}

public class TopAssisterRow
{
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string TeamName { get; set; } = string.Empty;
    public int TotalAssists { get; set; }
    public int MatchesPlayed { get; set; }
}

public class DisciplineRow
{
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string TeamName { get; set; } = string.Empty;
    public int YellowCards { get; set; }
    public int RedCards { get; set; }
    public int TotalCards => YellowCards + RedCards;
}

public class StandingRow
{
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public string CountryName { get; set; } = string.Empty;
    public int Played { get; set; }
    public int Wins { get; set; }
    public int Draws { get; set; }
    public int Losses { get; set; }
    public int GoalsFor { get; set; }
    public int GoalsAgainst { get; set; }
    public int GoalDifference => GoalsFor - GoalsAgainst;
    public int Points => Wins * 3 + Draws;
}

public class GoalLogRow
{
    public int GoalNo { get; set; }
    public int MatchNo { get; set; }
    public string MatchLabel { get; set; } = string.Empty;
    public string SeasonName { get; set; } = string.Empty;
    public int ScorerPersonNo { get; set; }
    public string ScorerName { get; set; } = string.Empty;
    public string CreditedTeamName { get; set; } = string.Empty;
    public short GoalMinute { get; set; }
    public string GoalType { get; set; } = string.Empty;
    public string? AssistPlayerName { get; set; }
}

public class CardLogRow
{
    public int CardNo { get; set; }
    public int MatchNo { get; set; }
    public string MatchLabel { get; set; } = string.Empty;
    public string SeasonName { get; set; } = string.Empty;
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string TeamName { get; set; } = string.Empty;
    public short CardMinute { get; set; }
    public string CardType { get; set; } = string.Empty;
}
