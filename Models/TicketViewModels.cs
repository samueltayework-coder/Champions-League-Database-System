namespace ChampionsLeague.Models;

public class TicketsIndexViewModel
{
    public List<MatchSummaryItem> AvailableMatches { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new();
    public string? LookupEmail { get; set; }
    public FanAccountInfo? CurrentFan { get; set; }
    public List<TicketItemViewModel> FanTickets { get; set; } = new();
}

public class BuyTicketViewModel
{
    public MatchSummaryItem Match { get; set; } = new();
    public List<string> TakenSeats { get; set; } = new();
    public List<FanAccountInfo> ExistingFans { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new();
    public int? SelectedFanNo { get; set; }
    public string SeatNumber { get; set; } = string.Empty;
    public decimal Price { get; set; } = 75.00m;
}

public class FanAccountInfo
{
    public int PersonNo { get; set; }
    public string FirstName { get; set; } = string.Empty;
    public string LastName { get; set; } = string.Empty;
    public string Email { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public int TicketCount { get; set; }
}

public class TicketItemViewModel
{
    public int TicketNo { get; set; }
    public int MatchNo { get; set; }
    public string MatchLabel { get; set; } = string.Empty;
    public string StageName { get; set; } = string.Empty;
    public string SeasonName { get; set; } = string.Empty;
    public string StadiumName { get; set; } = string.Empty;
    public DateTime MatchDatetime { get; set; }
    public int FanNo { get; set; }
    public string FanName { get; set; } = string.Empty;
    public string FanEmail { get; set; } = string.Empty;
    public string SeatNumber { get; set; } = string.Empty;
    public decimal Price { get; set; }
}
