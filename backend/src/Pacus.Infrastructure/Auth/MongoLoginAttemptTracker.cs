using MongoDB.Bson;
using MongoDB.Driver;
using Pacus.Application.Services;
using Pacus.Infrastructure.Mongo;

namespace Pacus.Infrastructure.Auth;

// Reserve a verification slot before hashing the credential. A single atomic
// Mongo operation serializes attempts across processes; a blocked attempt never
// extends the window. Keys are existing profile IDs and operation, not emails.
public sealed class MongoLoginAttemptTracker(MongoDbContext context) : ILoginAttemptTracker
{
    private const string CollectionName = "login_attempts";
    private IMongoCollection<BsonDocument> Attempts =>
        context.Database.GetCollection<BsonDocument>(CollectionName);

    public static Task<string> EnsureExpiryIndexAsync(MongoDbContext context) =>
        context.Database.GetCollection<BsonDocument>(CollectionName).Indexes.CreateOneAsync(
            new CreateIndexModel<BsonDocument>(
                Builders<BsonDocument>.IndexKeys.Ascending("expiresAt"),
                new CreateIndexOptions { Name = "login_attempt_expiry", ExpireAfter = TimeSpan.Zero }));

    public async Task<bool> TryBeginAsync(string key)
    {
        var now = DateTime.UtcNow;
        var expiry = now + LoginAttemptTracker.LockoutDuration;
        var limit = LoginAttemptTracker.MaxFailures;
        var fresh = new BsonDocument("$lte", new BsonArray {
            new BsonDocument("$ifNull", new BsonArray { "$expiresAt", new BsonDateTime(DateTime.UnixEpoch) }),
            new BsonDateTime(now)
        });
        var count = new BsonDocument("$ifNull", new BsonArray { "$count", 0 });
        var allowed = new BsonDocument("$or", new BsonArray {
            fresh, new BsonDocument("$lt", new BsonArray { count, limit })
        });
        var stage = new BsonDocument("$set", new BsonDocument {
            { "count", new BsonDocument("$cond", new BsonArray {
                fresh, 1, new BsonDocument("$min", new BsonArray {
                    new BsonDocument("$add", new BsonArray { count, 1 }), limit + 1
                })
            }) },
            { "expiresAt", new BsonDocument("$cond", new BsonArray {
                allowed, new BsonDateTime(expiry), "$expiresAt"
            }) }
        });
        var update = Builders<BsonDocument>.Update.Pipeline(
            PipelineDefinition<BsonDocument, BsonDocument>.Create(new[] { stage }));
        for (var attempt = 0; ; attempt++)
        {
            try
            {
                var entry = await Attempts.FindOneAndUpdateAsync(
                    Builders<BsonDocument>.Filter.Eq("_id", key), update,
                    new FindOneAndUpdateOptions<BsonDocument> { IsUpsert = true, ReturnDocument = ReturnDocument.After });
                return entry["count"].AsInt32 <= limit;
            }
            catch (MongoCommandException ex) when (ex.Code == 11000 && attempt < 2)
            {
                // Concurrent upsert of the same new key; retry against the existing row.
            }
        }
    }

    public Task ResetAsync(string key) =>
        Attempts.DeleteOneAsync(Builders<BsonDocument>.Filter.Eq("_id", key));
}
