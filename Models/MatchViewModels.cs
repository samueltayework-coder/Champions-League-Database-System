namespace ChampionsLeague.Models;

public class MatchSummaryItem
{
    public int MatchNo { get; set; }
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public int StageNo { get; set; }
    public string StageName { get; set; } = string.Empty;
    public int HomeTeamNo { get; set; }
    public string HomeTeamName { get; set; } = string.Empty;
    public int AwayTeamNo { get; set; }
    public string AwayTeamName { get; set; } = string.Empty;
    public int StadiumNo { get; set; }
    public string StadiumName { get; set; } = string.Empty;
    public int StadiumCapacity { get; set; }
    public DateTime MatchDatetime { get; set; }
    public bool IsPlayed { get; set; }
    public int HomeGoals { get; set; }
    public int AwayGoals { get; set; }
    public int TicketsSold { get; set; }
    public decimal TicketPrice { get; set; }
}

public class MatchesIndexViewModel
{
    public int? SelectedSeasonNo { get; set; }
    public int? SelectedStageNo { get; set; }
    public string StatusFilter { get; set; } = "all"; // all, played, upcoming
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<LookupOption> Stages { get; set; } = new();
    public List<MatchSummaryItem> Matches { get; set; } = new();
}

public class MatchCenterViewModel
{
    public MatchSummaryItem Match { get; set; } = new();
    public List<LineupPlayerItem> HomeLineup { get; set; } = new();
    public List<LineupPlayerItem> AwayLineup { get; set; } = new();
    public List<GoalEventItem> Goals { get; set; } = new();
    public List<CardEventItem> Cards { get; set; } = new();
    public List<MatchRefereeItem> Referees { get; set; } = new();
    public int TicketsRemaining => Math.Max(0, Match.StadiumCapacity - Match.TicketsSold);
}

public class LineupPlayerItem
{
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string PositionName { get; set; } = string.Empty;
    public short ShirtNumber { get; set; }
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public bool IsStarter { get; set; }
    public short MinutesPlayed { get; set; }
    public short Goals { get; set; }
    public short Assists { get; set; }
}

public class GoalEventItem
{
    public int GoalNo { get; set; }
    public int MatchNo { get; set; }
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public int ScorerPersonNo { get; set; }
    public string ScorerName { get; set; } = string.Empty;
    public short GoalMinute { get; set; }
    public string GoalType { get; set; } = string.Empty;
    public int? AssistPersonNo { get; set; }
    public string? AssistPlayerName { get; set; }
}

public class CardEventItem
{
    public int CardNo { get; set; }
    public int MatchNo { get; set; }
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public short CardMinute { get; set; }
    public string CardType { get; set; } = string.Empty;
}

public class MatchRefereeItem
{
    public int PersonNo { get; set; }
    public string RefereeName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string RefereeCategory { get; set; } = string.Empty;
    public short? FifaSinceYear { get; set; }
    public string RefereeRole { get; set; } = string.Empty;
}
