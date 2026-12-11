using System.IdentityModel.Tokens.Jwt;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using MongoDB.Bson;
using MongoDB.Driver;
using Pacus.Application.Services;
using Pacus.Infrastructure.Auth;
using Pacus.Infrastructure.Mongo;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;

namespace Pacus.IntegrationTests;

public class AuthHttpIntegrationTests : IClassFixture<MongoIntegrationFixture>
{
    private readonly MongoIntegrationFixture _mongo;

    public AuthHttpIntegrationTests(MongoIntegrationFixture mongo)
    {
        _mongo = mongo;
    }

    [Fact]
    public async Task AdultLogin_ShouldReturnTokenAndCorrectIdentity()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var family = await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/adult/login",
            new
            {
                email = family.AdultEmail,
                password = family.AdultPassword
            });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        var body = await response.Content.ReadFromJsonAsync<JsonElement>();

        Assert.True(body.TryGetProperty("token", out var tokenElement));
        Assert.True(body.TryGetProperty("userId", out var userIdElement));
        Assert.True(body.TryGetProperty("role", out var roleElement));
        Assert.True(body.TryGetProperty("name", out var nameElement));
        Assert.True(body.TryGetProperty("expiresAt", out _));

        var token = tokenElement.GetString();

        Assert.False(string.IsNullOrWhiteSpace(token));
        Assert.Equal(family.AdultUserId, userIdElement.GetString());
        Assert.Equal("Adult", roleElement.GetString());
        Assert.Equal(family.AdultName, nameElement.GetString());

        var jwt = new JwtSecurityTokenHandler().ReadJwtToken(token);

        Assert.Equal(family.AdultUserId, jwt.Subject);
        Assert.Equal("Adult", jwt.Claims.First(c =>
            c.Type == "role" ||
            c.Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/role").Value);

        var familyClaim = jwt.Claims.First(c => c.Type == "familyId");

        Assert.Equal(family.FamilyId, familyClaim.Value);
    }

    [Fact]
    public async Task AdultLogin_WithInvalidPassword_ShouldReturnUnauthorized()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var family = await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/adult/login",
            new
            {
                email = family.AdultEmail,
                password = "SenhaErrada123!"
            });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);

        var body = await response.Content.ReadFromJsonAsync<JsonElement>();

        Assert.Equal(
            "Email ou senha invalidos.",
            body.GetProperty("error").GetString());
    }

    [Fact]
    public async Task AdultLogin_WithUnknownEmail_ShouldReturnUnauthorized()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/adult/login",
            new
            {
                email = $"unknown-{Guid.NewGuid():N}@test.local",
                password = "Teste123!"
            });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task ChildLogin_ShouldReturnTokenWithChildRoleAndFamily()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var family = await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/child/login",
            new
            {
                userId = family.ChildUserId,
                pin = family.ChildPin
            });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        var body = await response.Content.ReadFromJsonAsync<JsonElement>();

        var token = body.GetProperty("token").GetString();

        Assert.False(string.IsNullOrWhiteSpace(token));
        Assert.Equal(family.ChildUserId, body.GetProperty("userId").GetString());
        Assert.Equal("Child", body.GetProperty("role").GetString());
        Assert.Equal(family.ChildName, body.GetProperty("name").GetString());

        var jwt = new JwtSecurityTokenHandler().ReadJwtToken(token);

        Assert.Equal(family.ChildUserId, jwt.Subject);

        var roleClaim = jwt.Claims.First(c =>
            c.Type == "role" ||
            c.Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/role");

        Assert.Equal("Child", roleClaim.Value);

        var familyClaim = jwt.Claims.First(c => c.Type == "familyId");

        Assert.Equal(family.FamilyId, familyClaim.Value);
    }

    [Fact]
    public async Task ChildLogin_WithInvalidPin_ShouldReturnUnauthorized()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var family = await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/child/login",
            new
            {
                userId = family.ChildUserId,
                pin = "9999"
            });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);

        var body = await response.Content.ReadFromJsonAsync<JsonElement>();

        Assert.Equal(
            "Perfil ou PIN invalidos.",
            body.GetProperty("error").GetString());
    }

    [Fact]
    public async Task ChildLogin_WithInvalidUserId_ShouldReturnUnauthorized()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        await BootstrapAsync(client);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/child/login",
            new
            {
                userId = "nao-e-object-id",
                pin = "1234"
            });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task ProtectedEndpoint_WithoutToken_ShouldReturnUnauthorized()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var response = await client.GetAsync(
            "/api/v1/pacus/me/habitat");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task ChildToken_ShouldBeRejectedByAdultOnlyEndpoint()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();

        var family = await BootstrapAsync(client);

        var login = await client.PostAsJsonAsync(
            "/api/v1/auth/child/login",
            new
            {
                userId = family.ChildUserId,
                pin = family.ChildPin
            });

        Assert.Equal(HttpStatusCode.OK, login.StatusCode);

        var loginBody =
            await login.Content.ReadFromJsonAsync<JsonElement>();

        var token = loginBody.GetProperty("token").GetString();

        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", token);

        var response = await client.PutAsJsonAsync(
            "/api/v1/pacus/me/habitat",
            new
            {
                elements = new
                {
                    water = true,
                    plants = new[] { "plant" },
                    rocks = Array.Empty<string>(),
                    hidingSpots = Array.Empty<string>(),
                    bubbles = true
                },
                bounds = new
                {
                    width = 100,
                    height = 80
                },
                theme = "default"
            });

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task RevokeSessions_RejectsOldTokensAndAllowsNewLogin()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();
        var family = await BootstrapAsync(client);
        async Task<string> Login()
        {
            using var response = await client.PostAsJsonAsync("/api/v1/auth/adult/login",
                new { email = family.AdultEmail, password = family.AdultPassword });
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString()!;
        }
        var first = await Login();
        var second = await Login();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", first);
        Assert.Equal(HttpStatusCode.NoContent, (await client.PostAsync("/api/v1/auth/revoke-sessions", null)).StatusCode);
        foreach (var old in new[] { first, second })
        {
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", old);
            Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/points")).StatusCode);
        }
        client.DefaultRequestHeaders.Authorization = null;
        var fresh = await Login();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", fresh);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/v1/points")).StatusCode);
    }

    [Fact]
    public async Task ChangingMemberPin_RevokesOldMemberToken()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();
        var family = await BootstrapAsync(client);
        var member = await client.PostAsJsonAsync("/api/v1/auth/child/login",
            new { userId = family.ChildUserId, pin = family.ChildPin });
        var oldToken = (await member.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString();
        var adult = await client.PostAsJsonAsync("/api/v1/auth/adult/login",
            new { email = family.AdultEmail, password = family.AdultPassword });
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer",
            (await adult.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString());
        Assert.Equal(HttpStatusCode.NoContent, (await client.PutAsJsonAsync(
            $"/api/v1/family/children/{family.ChildUserId}/pin", new { newPin = "4321" })).StatusCode);
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", oldToken);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/points")).StatusCode);
        client.DefaultRequestHeaders.Authorization = null;
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsJsonAsync("/api/v1/auth/child/login",
            new { userId = family.ChildUserId, pin = "4321" })).StatusCode);
    }

    [Fact]
    public async Task DurableAttemptSlots_AreAtomicAcrossTrackerInstances()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();
        var mongo = factory.Services.GetRequiredService<MongoDbContext>();
        var key = "child:" + ObjectId.GenerateNewId();
        var results = await Task.WhenAll(Enumerable.Range(0, 12)
            .Select(_ => new MongoLoginAttemptTracker(mongo).TryBeginAsync(key)));
        Assert.Equal(LoginAttemptTracker.MaxFailures, results.Count(x => x));
        Assert.False(await new MongoLoginAttemptTracker(mongo).TryBeginAsync(key));
        await mongo.Database.GetCollection<BsonDocument>("login_attempts").UpdateOneAsync(
            Builders<BsonDocument>.Filter.Eq("_id", key),
            Builders<BsonDocument>.Update.Set("expiresAt", new BsonDateTime(DateTime.UtcNow.AddSeconds(-1))));
        Assert.True(await new MongoLoginAttemptTracker(mongo).TryBeginAsync(key));
    }

    [Fact]
    public async Task BrowserCookie_RequiresOriginAndMarkerAndSupportsBoundedRenewalAndLogout()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString, "required");
        using var client = factory.CreateClient(new WebApplicationFactoryClientOptions
        {
            BaseAddress = new Uri("https://api.pacus.com.br"),
            HandleCookies = false
        });
        var family = await BootstrapAsync(client);
        client.DefaultRequestHeaders.Add("Origin", "https://www.pacus.com.br");
        client.DefaultRequestHeaders.Add("X-Pacus-Client", "web-cookie-v1");
        var login = await client.PostAsJsonAsync("/api/v1/auth/adult/login",
            new { email = family.AdultEmail, password = family.AdultPassword });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        var body = await login.Content.ReadFromJsonAsync<JsonElement>();
        var marker = body.GetProperty("token").GetString()!;
        Assert.StartsWith("cookie:", marker);
        var setCookie = login.Headers.GetValues("Set-Cookie").Single(h => h.StartsWith("__Host-pacus-session="));
        var flags = setCookie.ToLowerInvariant();
        Assert.Contains("httponly", flags);
        Assert.Contains("secure", flags);
        Assert.Contains("samesite=strict", flags);
        Assert.DoesNotContain("domain=", flags);
        Assert.DoesNotContain(marker, setCookie);
        client.DefaultRequestHeaders.Add("X-Pacus-Session", marker);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/points")).StatusCode);
        client.DefaultRequestHeaders.Add("Cookie", setCookie.Split(';')[0]);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/v1/points")).StatusCode);
        client.DefaultRequestHeaders.Remove("Origin");
        client.DefaultRequestHeaders.Add("Origin", "https://example.invalid");
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/points")).StatusCode);
        client.DefaultRequestHeaders.Remove("Origin");
        client.DefaultRequestHeaders.Add("Origin", "https://www.pacus.com.br");
        var sessions = factory.Services.GetRequiredService<MongoDbContext>().Database.GetCollection<BsonDocument>("browser_sessions");
        var filter = Builders<BsonDocument>.Filter.Eq("marker", marker);
        var before = await sessions.Find(filter).SingleAsync();
        var soon = DateTime.UtcNow.AddHours(1);
        await sessions.UpdateOneAsync(filter, Builders<BsonDocument>.Update.Set("expiresAt", new BsonDateTime(soon)));
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/v1/points")).StatusCode);
        var after = await sessions.Find(filter).SingleAsync();
        Assert.True(after["expiresAt"].AsBsonDateTime.ToUniversalTime() > soon);
        Assert.Equal(before["absoluteExpiry"], after["absoluteExpiry"]);
        Assert.Equal(HttpStatusCode.NoContent, (await client.PostAsync("/api/v1/auth/logout", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/points")).StatusCode);
    }

    private static async Task<TestFamily> BootstrapAsync(HttpClient client)
    {
        var suffix = Guid.NewGuid().ToString("N")[..8];

        var adultName = $"Adulto {suffix}";
        var adultEmail = $"adult-{suffix}@test.local";
        var adultPassword = "Teste123!";
        var childName = $"Crianca {suffix}";
        var childPin = "1234";

        var response = await client.PostAsJsonAsync(
            "/api/v1/bootstrap",
            new
            {
                adultName,
                adultEmail,
                adultPassword,
                childName,
                childPin,
                responsibleConsent = true
            });

        Assert.Contains(
            response.StatusCode,
            new[]
            {
                HttpStatusCode.OK,
                HttpStatusCode.Created
            });

        var body =
            await response.Content.ReadFromJsonAsync<JsonElement>();

        return new TestFamily(
            AdultUserId: body.GetProperty("adultUserId").GetString()!,
            ChildUserId: body.GetProperty("childUserId").GetString()!,
            FamilyId: body.GetProperty("familyId").GetString()!,
            AdultName: adultName,
            AdultEmail: adultEmail,
            AdultPassword: adultPassword,
            ChildName: childName,
            ChildPin: childPin);
    }

    private sealed record TestFamily(
        string AdultUserId,
        string ChildUserId,
        string FamilyId,
        string AdultName,
        string AdultEmail,
        string AdultPassword,
        string ChildName,
        string ChildPin);
}
