using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using MongoDB.Bson;
using MongoDB.Driver;
using Pacus.Application.DTOs;
using Pacus.Application.Interfaces;
using Pacus.Infrastructure.Mongo;

namespace Pacus.Api.Security;

// Staged behind configuration. An opaque HttpOnly credential, not a JWT,
// authenticates browser requests; the public marker only binds a tab to its
// account and cannot authenticate a request without the cookie.
public sealed class BrowserSessionService(MongoDbContext mongo, IUserRepository users, IConfiguration config)
{
    public const string Scheme = "PacusBrowser";
    public const string CookieName = "__Host-pacus-session";
    public const string ApiHost = "api.pacus.com.br";
    public const string ClientHeader = "X-Pacus-Client";
    public const string ClientValue = "web-cookie-v1";
    public const string MarkerHeader = "X-Pacus-Session";
    private static readonly TimeSpan IdleLifetime = TimeSpan.FromDays(7);
    private static readonly TimeSpan AbsoluteLifetime = TimeSpan.FromDays(30);
    private IMongoCollection<BsonDocument> Sessions => mongo.Database.GetCollection<BsonDocument>("browser_sessions");

    public static string Mode(IConfiguration configuration) =>
        configuration["PACUS_BROWSER_SESSIONS"]?.Trim().ToLowerInvariant() switch
        {
            "staged" => "staged",
            "required" => "required",
            _ => "off"
        };

    public bool Enabled => Mode(config) != "off";
    public bool Required => Mode(config) == "required";
    public static bool HasClientHeader(HttpRequest request) =>
        request.Headers[ClientHeader].Count == 1 && request.Headers[ClientHeader] == ClientValue;
    public bool WantsCookie(HttpRequest request) => Required || HasClientHeader(request);

    public bool IsAllowed(HttpRequest request) => Enabled &&
        string.Equals(request.Host.Host, ApiHost, StringComparison.OrdinalIgnoreCase) &&
        request.Headers.Origin.Count == 1 &&
        string.Equals(request.Headers.Origin.ToString(), CorsOriginPolicy.OfficialOrigin, StringComparison.Ordinal) &&
        HasClientHeader(request);

    private static string RandomHex(int bytes) => Convert.ToHexString(RandomNumberGenerator.GetBytes(bytes)).ToLowerInvariant();
    private static string Hash(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));
    private static bool ValidHex(string? value, int length) =>
        value is not null && value.Length == length && value.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f');

    private static CookieOptions Options(DateTimeOffset? expires = null) => new()
    {
        HttpOnly = true, Secure = true, SameSite = SameSiteMode.Strict, Path = "/",
        Expires = expires, IsEssential = true
    };

    public static Task<string> EnsureExpiryIndexAsync(MongoDbContext mongo) =>
        mongo.Database.GetCollection<BsonDocument>("browser_sessions").Indexes.CreateOneAsync(
            new CreateIndexModel<BsonDocument>(Builders<BsonDocument>.IndexKeys.Ascending("expiresAt"),
                new CreateIndexOptions { Name = "browser_session_expiry", ExpireAfter = TimeSpan.Zero }));

    public async Task<AuthResponse> IssueAsync(HttpContext context, AuthResponse authenticated)
    {
        if (!IsAllowed(context.Request)) throw new UnauthorizedAccessException("Origem de sessão inválida.");
        // The token is generated inside AuthService, not provided by the caller.
        // Preserve its credential version even if a password reset races login.
        var jwt = new JwtSecurityTokenHandler().ReadJwtToken(authenticated.Token);
        var version = jwt.Claims.Single(c => c.Type == "session_version").Value;
        var userId = ObjectId.Parse(authenticated.UserId);
        var secret = RandomHex(32);
        var marker = "cookie:" + RandomHex(16);
        var now = DateTime.UtcNow;
        var absolute = now + AbsoluteLifetime;
        var expires = now + IdleLifetime;
        await Sessions.InsertOneAsync(new BsonDocument
        {
            { "_id", Hash(secret) }, { "userId", userId }, { "version", version },
            { "marker", marker }, { "createdAt", new BsonDateTime(now) },
            { "expiresAt", new BsonDateTime(expires) }, { "absoluteExpiry", new BsonDateTime(absolute) }
        }, cancellationToken: context.RequestAborted);
        // Rotate on each login. A previous cookie from this browser is no longer useful.
        var old = context.Request.Cookies[CookieName];
        if (ValidHex(old, 64))
            await Sessions.DeleteOneAsync(Builders<BsonDocument>.Filter.Eq("_id", Hash(old!)), context.RequestAborted);
        context.Response.Cookies.Append(CookieName, secret, Options(new DateTimeOffset(absolute)));
        return authenticated with { Token = marker, ExpiresAt = expires };
    }

    public async Task<ClaimsPrincipal?> AuthenticateAsync(HttpContext context)
    {
        if (!IsAllowed(context.Request)) return null;
        var secret = context.Request.Cookies[CookieName];
        var marker = context.Request.Headers[MarkerHeader].ToString();
        if (!ValidHex(secret, 64) || !marker.StartsWith("cookie:", StringComparison.Ordinal) ||
            !ValidHex(marker[7..], 32)) return null;
        var now = DateTime.UtcNow;
        var f = Builders<BsonDocument>.Filter;
        var valid = f.Eq("_id", Hash(secret!)) & f.Eq("marker", marker) &
            f.Gt("expiresAt", new BsonDateTime(now)) & f.Gt("absoluteExpiry", new BsonDateTime(now));
        var session = await Sessions.Find(valid).FirstOrDefaultAsync(context.RequestAborted);
        if (session is null) return null;
        var user = await users.GetByIdAsync(session["userId"].AsObjectId);
        if (user is null || session["version"].AsString != (user.SessionVersion ?? "initial")) return null;

        // Slide only near expiry to avoid a write on every poll; never beyond
        // the absolute lifetime. A deleted session is never recreated here.
        var expiration = session["expiresAt"].AsBsonDateTime.ToUniversalTime();
        var absolute = session["absoluteExpiry"].AsBsonDateTime.ToUniversalTime();
        if (expiration - now < IdleLifetime - TimeSpan.FromDays(1))
        {
            var next = now + IdleLifetime;
            if (next > absolute) next = absolute;
            if (next > expiration)
                await Sessions.UpdateOneAsync(valid, Builders<BsonDocument>.Update.Max("expiresAt", new BsonDateTime(next)),
                    cancellationToken: context.RequestAborted);
        }

        return new ClaimsPrincipal(new ClaimsIdentity(new[]
        {
            new Claim(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new Claim(ClaimTypes.Role, user.Role.ToString()),
            new Claim("familyId", user.FamilyId.ToString()),
            new Claim("name", user.Name)
        }, Scheme));
    }

    public async Task EndAsync(HttpContext context)
    {
        var secret = context.Request.Cookies[CookieName];
        if (ValidHex(secret, 64))
            await Sessions.DeleteOneAsync(Builders<BsonDocument>.Filter.Eq("_id", Hash(secret!)), context.RequestAborted);
        context.Response.Cookies.Delete(CookieName, Options());
    }
}
