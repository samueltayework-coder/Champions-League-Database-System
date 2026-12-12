using System.Text.Json;

namespace ChampionsLeague.Models;

public class TicketPriceService
{
    private readonly string _filePath;
    private readonly object _lock = new();
    private Dictionary<int, decimal> _prices = new();

    public TicketPriceService(IWebHostEnvironment env)
    {
        var dataDir = Path.Combine(env.ContentRootPath, "App_Data");
        Directory.CreateDirectory(dataDir);
        _filePath = Path.Combine(dataDir, "ticket_prices.json");
        Load();
    }

    public static decimal GetDefaultPriceForStage(string? stageName) => stageName switch
    {
        "Final" => 250.00m,
        "Knockout" => 140.00m,
        "Qualifying Round" => 55.00m,
        _ => 85.00m
    };

    public decimal GetPrice(int matchNo, string? stageName = null)
    {
        lock (_lock)
        {
            if (_prices.TryGetValue(matchNo, out var customPrice))
                return customPrice;
            return GetDefaultPriceForStage(stageName);
        }
    }

    public void SetPrice(int matchNo, decimal price)
    {
        if (price < 0)
            throw new ArgumentOutOfRangeException(nameof(price), "Ticket price cannot be negative.");

        lock (_lock)
        {
            _prices[matchNo] = Math.Round(price, 2);
            Save();
        }
    }

    private void Load()
    {
        lock (_lock)
        {
            if (!File.Exists(_filePath)) return;
            try
            {
                var json = File.ReadAllText(_filePath);
                var data = JsonSerializer.Deserialize<Dictionary<int, decimal>>(json);
                if (data != null) _prices = data;
            }
            catch
            {
                _prices = new Dictionary<int, decimal>();
            }
        }
    }

    private void Save()
    {
        var json = JsonSerializer.Serialize(_prices, new JsonSerializerOptions { WriteIndented = true });
        File.WriteAllText(_filePath, json);
    }
}
