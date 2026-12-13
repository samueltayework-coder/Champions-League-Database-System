using Npgsql;

namespace ChampionsLeague.Models;

public class Database
{
    private readonly string _connectionString;

    public Database(IConfiguration configuration)
    {
        _connectionString =
            configuration.GetConnectionString("DefaultConnection")
            ?? throw new InvalidOperationException(
                "Veritabanı bağlantı dizesi bulunamadı."
            );
    }

    public NpgsqlConnection GetConnection()
    {
        return new NpgsqlConnection(_connectionString);
    }

    public static string FormatPostgresError(PostgresException ex)
    {
        if (ex.SqlState == "P0001")
        {
            var msg = ex.MessageText ?? "";
            if (msg.Contains("is finalized (locked)", StringComparison.OrdinalIgnoreCase))
                return "Bu sezon kesinleşmiştir (kilitlidir). Değişiklik yapabilmek için önce sezon kilidini açın.";
            if (msg.Contains("exactly 36 teams are required", StringComparison.OrdinalIgnoreCase))
                return "Sezonu kesinleştirmek için tam olarak 36 takım kayıtlı olmalıdır.";
            if (msg.Contains("Cannot delete team", StringComparison.OrdinalIgnoreCase))
                return "Bu takım kesinleşmiş (kilitli) bir sezona ait olduğu için silinemez. Önce sezon kilidini açın.";
            if (msg.Contains("Cannot modify team", StringComparison.OrdinalIgnoreCase))
                return "Bu takım kesinleşmiş (kilitli) bir sezona ait olduğu için adı, stadyumu veya ülkesi değiştirilemez. Önce sezon kilidini açın.";
            if (msg.Contains("more than 36 teams", StringComparison.OrdinalIgnoreCase))
                return "Bir sezonda en fazla 36 takım bulunabilir.";
            if (msg.Contains("UEFA", StringComparison.OrdinalIgnoreCase))
                return "Yalnızca UEFA üyesi ülkelerden takımlar eklenebilir.";
            if (msg.Contains("Assists are only allowed for Normal goals", StringComparison.OrdinalIgnoreCase))
                return "Asist yalnızca Normal goller için eklenebilir (Penaltı, Duran Top veya Kendi Kalesine gollerde asist olamaz).";
            if (msg.Contains("cannot assist their own goal", StringComparison.OrdinalIgnoreCase))
                return "Bir oyuncu kendi attığı gole asist yapamaz.";
            if (msg.Contains("must play for the same team", StringComparison.OrdinalIgnoreCase))
                return "Asist yapan oyuncu golü atan oyuncuyla aynı takımda oynamalıdır.";
            if (msg.Contains("Own-goal must be credited", StringComparison.OrdinalIgnoreCase))
                return "Kendi kalesine atılan gol rakip takıma yazılmalıdır.";
            if (msg.Contains("not registered in season", StringComparison.OrdinalIgnoreCase))
                return "Maçtaki ev sahibi ve deplasman takımlarının her ikisi de bu sezona kayıtlı olmalıdır.";
            if (msg.Contains("already played match", StringComparison.OrdinalIgnoreCase))
                return "Oynanmış bir maç için bilet satılamaz.";
            if (msg.Contains("already started or passed", StringComparison.OrdinalIgnoreCase))
                return "Başlama saati geçmiş bir maç için bilet satılamaz.";
            if (msg.Contains("Stadium capacity", StringComparison.OrdinalIgnoreCase))
                return "Bu maç için stadyum kapasitesi dolmuştur.";
            if (msg.Contains("already assigned", StringComparison.OrdinalIgnoreCase))
                return "Bu hakem rolü veya hakem bu maça zaten atanmış.";
            return msg;
        }

        if (ex.SqlState == "23514")
        {
            return ex.ConstraintName switch
            {
                "seasonNameCheck" => "Sezon adı 1992'den başlayarak ardışık YYYY-YYYY biçiminde olmalıdır (örn. 2026-2027).",
                "matchDifferentTeamsCheck" => "Ev sahibi takım ile deplasman takımı farklı olmalıdır.",
                "goalMinuteCheck" => "Gol dakikası 1 ile 130 arasında olmalıdır.",
                "goalTypeCheck" => "Gol türü Normal, Penaltı, Duran Top veya Kendi Kalesine olmalıdır.",
                "goalAssistDifferentPlayer" => "Bir oyuncu kendi attığı gole asist yapamaz.",
                "goalAssistNormalOnlyCheck" => "Asist yalnızca Normal goller için eklenebilir (Penaltı, Duran Top veya Kendi Kalesine gollerde asist olamaz).",
                "cardMinuteCheck" => "Kart dakikası 1 ile 130 arasında olmalıdır.",
                "cardTypeCheck" => "Kart türü Sarı veya Kırmızı olmalıdır.",
                "matchPlayerMinutesCheck" => "Oynanan dakika 0 ile 130 arasında olmalıdır.",
                "matchPlayerGoalsCheck" => "Gol sayısı negatif olamaz.",
                "matchPlayerAssistsCheck" => "Asist sayısı negatif olamaz.",
                "seasonPlayerShirtCheck" => "Forma numarası 1 ile 99 arasında olmalıdır.",
                "playerHeightCheck" => "Oyuncu boyu 0 ile 300 cm arasında olmalıdır.",
                "refereeYearCheck" => "FIFA başlangıç yılı 1904'ten büyük olmalıdır.",
                "fanEmailCheck" => "Taraftar e-postası @gmail.com, @outlook.com, @hotmail.com veya @yahoo.com uzantılı olmalıdır.",
                "ticketPriceCheck" => "Bilet fiyatı negatif olamaz.",
                "stadiumCapacityCheck" => "Stadyum kapasitesi negatif olamaz.",
                "stageNameCheck" => "Aşama adı geçerli turnuva aşamalarından biri olmalıdır.",
                "personTypeCheck" => "Kişi türü yalnızca Player, Coach, Referee veya Fan olabilir.",
                "matchRefereeRoleCheck" => "Geçersiz hakem görevi.",
                _ => ex.MessageText
            };
        }

        if (ex.SqlState == "23505")
        {
            return ex.ConstraintName switch
            {
                "seasonNameUnique" => "Bu isimde bir sezon zaten mevcut.",
                "seasonPlayerPK" or "seasonPlayerOneTeam" => "Bu oyuncu bu sezonda zaten bir takıma kayıtlı.",
                "seasonPlayerShirtUnique" => "Bu forma numarası bu takımda başka bir oyuncu tarafından kullanılıyor.",
                "ticketSeatUnique" => "Bu koltuk bu maç için zaten satılmış. Lütfen başka bir koltuk seçin.",
                "fanEmailUnique" => "Bu e-posta adresiyle kayıtlı bir taraftar zaten mevcut.",
                "stageNameUnique" => "Bu aşama zaten mevcut.",
                "teamNameUnique" => "Bu isimde bir takım zaten mevcut.",
                "seasonTeamPK" => "Bu takım seçili sezona zaten kayıtlı.",
                "matchPlayerPK" => "Bu oyuncu maç kadrosunda zaten yer alıyor.",
                "matchRefereePK" => "Bu hakem bu maça zaten atanmış.",
                _ => ex.Detail ?? ex.MessageText
            };
        }

        if (ex.SqlState == "23503")
        {
            return ex.ConstraintName switch
            {
                "goalMatchPlayerFK" or "goalPlayerFK" => "Gol kaydetmeden önce golü atan oyuncu maç kadrosuna eklenmelidir.",
                "cardMatchPlayerFK" or "cardPlayerFK" => "Kart göstermeden önce oyuncu maç kadrosuna eklenmelidir.",
                "matchPlayerSeasonPlayerFK" => "Oyuncu maç kadrosuna eklenmeden önce takımın sezon kadrosuna kayıtlı olmalıdır.",
                "seasonPlayerSeasonTeamFK" => "Oyuncu eklemeden önce takım bu sezona kayıtlı olmalıdır.",
                _ => "İlişkili kayıtlar bulunduğu için bu işlem tamamlanamıyor."
            };
        }

        return ex.MessageText;
    }
}
