namespace ChampionsLeague.Models;

public class StandingsPageViewModel
{
    public int SelectedSeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public bool IsFinalized { get; set; }
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<StandingTableEntry> Rows { get; set; } = new();
}

public class StandingTableEntry : StandingRow
{
    public List<string> Form { get; set; } = new(); // "W", "D", "L" (latest last)
}
