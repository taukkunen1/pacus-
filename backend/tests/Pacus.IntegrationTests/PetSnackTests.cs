using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
namespace Pacus.IntegrationTests;
public class PetSnackTests : IClassFixture<MongoIntegrationFixture>
{
    [Fact]
    public void LegacyIntegerEntriesRemainReadable()
    {
        var map = MongoDB.Bson.Serialization.BsonClassMap.LookupClassMap(typeof(Pacus.Domain.Entities.PointTransaction));
        var old = new MongoDB.Bson.BsonDocument {
            { map.GetMemberMap("Points").ElementName, 5 },
            { map.GetMemberMap("BalanceAfter").ElementName, 12 }
        };
        var entry = MongoDB.Bson.Serialization.BsonSerializer.Deserialize<Pacus.Domain.Entities.PointTransaction>(old);
        Assert.Equal(5m, entry.Points);
        Assert.Equal(12m, entry.BalanceAfter);
    }

    private readonly MongoIntegrationFixture _mongo;
    public PetSnackTests(MongoIntegrationFixture mongo)
    {
        _mongo = mongo;
    }
    [Fact]
    public async Task SharedSnack_ChargesOnceAndPreservesAge()
    {
        using var factory = new PacusApiFactory(_mongo.ConnectionString);
        using var client = factory.CreateClient();
        var suffix = Guid.NewGuid().ToString("N")[..8];
        var bootstrapRequest = new
        {
            adultName = $"Adulto {suffix}",
            adultEmail = $"adult-{suffix}@test.local",
            adultPassword = "Teste123!",
            childName = $"Crianca {suffix}",
            childPin = "1234",
            responsibleConsent = true
        };
        var bootstrapResponse = await client.PostAsJsonAsync(
            "/api/v1/bootstrap",
            bootstrapRequest);
        Assert.Contains(
            bootstrapResponse.StatusCode,
            new[]
            {
                HttpStatusCode.OK,
                HttpStatusCode.Created
            });
        var bootstrap =
            await bootstrapResponse.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(
            bootstrap.TryGetProperty("childUserId", out var childUserIdElement));
        var childUserId = childUserIdElement.GetString();
        Assert.False(
            string.IsNullOrWhiteSpace(childUserId));
        Assert.Contains(
            bootstrapResponse.StatusCode,
            new[]
            {
                HttpStatusCode.OK,
                HttpStatusCode.Created
            });
        var loginResponse = await client.PostAsJsonAsync(
            "/api/v1/auth/adult/login",
            new
            {
                email = bootstrapRequest.adultEmail,
                password = bootstrapRequest.adultPassword
            });
        Assert.Equal(
            HttpStatusCode.OK,
            loginResponse.StatusCode);
        var login =
            await loginResponse.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(
            login.TryGetProperty("token", out var tokenElement));
        var token = tokenElement.GetString();
        Assert.False(
            string.IsNullOrWhiteSpace(token));
        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue(
                "Bearer",
                token);
        const string feed = "/api/v1/pacus/feed";
        const string choose = "/api/v1/pacus/egg/";
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(choose + "invalid", new { })).StatusCode);
        var choices = await Task.WhenAll(client.PostAsJsonAsync(choose + "dragon", new { }),
            client.PostAsJsonAsync(choose + "duck", new { }));
        var winner = Assert.Single(choices.Where(x => x.IsSuccessStatusCode));
        Assert.Single(choices.Where(x => x.StatusCode == HttpStatusCode.Conflict));
        var initial = await winner.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(0m, initial.GetProperty("balance").GetDecimal());
        var third = initial.GetProperty("companion");
        Assert.Equal(0, third.GetProperty("totalClosedDays").GetInt32());
        var retry = await client.PostAsJsonAsync(choose + third.GetProperty("species").GetString(), new { });
        retry.EnsureSuccessStatusCode();
        const string names = "/api/v1/pacus/names/";
        Assert.Equal(HttpStatusCode.NotFound, (await client.PostAsJsonAsync(names + "turtle", new { name = "Lua" })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(names + "axolotl", new { name = "  " })).StatusCode);
        (await client.PostAsJsonAsync(names + "axolotl", new { name = "Pingo" })).EnsureSuccessStatusCode();
        (await client.PostAsJsonAsync(names + "companion", new { name = "  Faísca  " })).EnsureSuccessStatusCode();
        var named = await client.GetFromJsonAsync<JsonElement>("/api/v1/pacus/me");
        Assert.Equal("Pingo", named.GetProperty("name").GetString());
        Assert.Equal("Faísca", named.GetProperty("companionName").GetString());
        var egg = await client.PostAsJsonAsync(feed, new { });
        Assert.Equal(HttpStatusCode.BadRequest, egg.StatusCode);
        (await client.PutAsJsonAsync("/api/v1/pacus/me/state",
            new { stage = "Adult", totalClosedDays = 47 })).EnsureSuccessStatusCode();
        Assert.False((await client.PostAsJsonAsync(feed, new { })).IsSuccessStatusCode);
        (await client.PostAsJsonAsync("/api/v1/points/adjust", new { balance = 5 })).EnsureSuccessStatusCode();
        var snapshot = await client.GetFromJsonAsync<JsonElement>("/api/v1/pacus/companions/turtle");
        var date = snapshot.GetProperty("mealDay").GetString();
        Assert.Equal(0, snapshot.GetProperty("mealsServed").GetInt32());
        var first = $"{feed}?day={date}&portion=1";
        var second = $"{feed}?day={date}&portion=2";
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(second, new { })).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(feed + "?day=2000-01-01", new { })).StatusCode);
        var responses = await Task.WhenAll(client.PostAsJsonAsync(first, new { }),
            client.PostAsJsonAsync(first, new { }));
        foreach (var response in responses)
        {
            response.EnsureSuccessStatusCode();
            var result = await response.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal(1, result.GetProperty("mealsServed").GetInt32());
            Assert.True(result.GetProperty("fedToday").GetBoolean());
            Assert.InRange(result.GetProperty("satietySeconds").GetInt32(), 42500, 43200);
            Assert.Equal(third.GetProperty("species").GetString(),
                result.GetProperty("companion").GetProperty("species").GetString());
            Assert.Equal(4.9m, result.GetProperty("balance").GetDecimal());
            Assert.Equal(JsonValueKind.Null, result.GetProperty("animal").ValueKind);
        }
        var seconds = await Task.WhenAll(client.PostAsJsonAsync(second, new { }),
            client.PostAsJsonAsync(second, new { }));
        foreach (var response in seconds)
        {
            response.EnsureSuccessStatusCode();
            var data = await response.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal(2, data.GetProperty("mealsServed").GetInt32());
            Assert.Equal(4.8m, data.GetProperty("balance").GetDecimal());
        }
        Assert.Equal(HttpStatusCode.BadRequest,
            (await client.PostAsJsonAsync(feed + "?portion=3", new { })).StatusCode);
        var state = await client.GetFromJsonAsync<JsonElement>("/api/v1/pacus/me/state");
        Assert.Equal(47, state.GetProperty("totalClosedDays").GetInt32());
        var wallet = await client.GetFromJsonAsync<JsonElement>("/api/v1/points");
        Assert.Equal(4.8m, wallet.GetProperty("balance").GetDecimal());
    }
}
