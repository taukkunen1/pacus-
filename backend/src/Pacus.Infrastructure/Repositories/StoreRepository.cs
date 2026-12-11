using MongoDB.Bson;
using MongoDB.Driver;
using Pacus.Application.Exceptions;
using Pacus.Application.Services;
using Pacus.Application.Interfaces;
using Pacus.Domain.Entities;
using Pacus.Domain.Enums;
using Pacus.Infrastructure.Mongo;

namespace Pacus.Infrastructure.Repositories;

public class StoreRepository : IStoreRepository
{
    private readonly MongoDbContext _context;

    public StoreRepository(MongoDbContext context) => _context = context;

    public Task<List<StoreItem>> GetActiveItemsAsync(ObjectId userId) =>
        _context.StoreItems.Find(i => i.FamilyId == userId && i.Active)
            .SortBy(i => i.Cost)
            .ToListAsync();

    public async Task<StoreItem?> GetItemByIdAsync(ObjectId id) =>
        await _context.StoreItems.Find(i => i.Id == id).FirstOrDefaultAsync();

    public async Task<StoreItem> CreateItemAsync(StoreItem item)
    {
        await _context.StoreItems.InsertOneAsync(item);
        return item;
    }

    public async Task UpdateItemAsync(StoreItem item)
    {
        var expected = item.Version;
        var f = Builders<StoreItem>.Filter;
        var filter = f.Eq(i => i.Id, item.Id) & f.Eq(i => i.FamilyId, item.FamilyId) &
            (expected == 0 ? f.Or(f.Eq(i => i.Version, 0), f.Exists(i => i.Version, false))
                           : f.Eq(i => i.Version, expected));
        item.Version = expected + 1;
        var result = await _context.StoreItems.ReplaceOneAsync(filter, item);
        if (result.MatchedCount != 1)
        {
            item.Version = expected;
            throw new ConflictException("Item alterado em outra operação. Atualize a loja.");
        }
    }

    public async Task<Redemption?> GetRedemptionByIdAsync(ObjectId id) =>
        await _context.Redemptions.Find(r => r.Id == id).FirstOrDefaultAsync();

    public async Task<Redemption> CreateRedemptionAsync(Redemption redemption)
    {
        await _context.Redemptions.InsertOneAsync(redemption);
        return redemption;
    }

    public Task UpdateRedemptionAsync(Redemption redemption) =>
        _context.Redemptions.ReplaceOneAsync(r => r.Id == redemption.Id, redemption);

    // All mutations for review commit together or none commit. Serialize spending
    // on the same wallet as pet purchases; the transaction callback has no external effects.
    public async Task<Redemption> ReviewAsync(ObjectId familyId, ObjectId redemptionId, ObjectId actorId, bool approve, string date)
    {
        using var session = await _context.Database.Client.StartSessionAsync();
        return await session.WithTransactionAsync(async (handle, ct) =>
        {
            if (approve)
            {
                var wallet = await _context.Pacus.UpdateOneAsync(handle,
                    p => p.FamilyId == familyId,
                    Builders<Pacus.Domain.Entities.Pacus>.Update.Inc(p => p.WalletSpendVersion, 1),
                    cancellationToken: ct);
                if (wallet.MatchedCount != 1)
                    throw new ConflictException("Carteira indisponível. Atualize e tente novamente.");
            }

            var redemption = await _context.Redemptions.Find(handle,
                r => r.Id == redemptionId && r.FamilyId == familyId).FirstOrDefaultAsync(ct);
            if (redemption is null) throw new NotFoundException("Resgate nao encontrado.");
            if (redemption.Status != RedemptionStatus.Pending)
                throw new ConflictException("Este resgate ja foi revisado.");

            // Older versions could debit before updating the request. Do not
            // silently charge again or mark a previously charged request rejected.
            var previous = await _context.PointTransactions.Find(handle,
                t => t.FamilyId == familyId && t.Type == PointTransactionType.Redemption &&
                    ((t.SourceType == "redemption" && t.SourceId == redemptionId.ToString()) ||
                     t.TaskId == redemptionId.ToString())).FirstOrDefaultAsync(ct);
            if (previous is not null)
                throw new ConflictException("Pedido antigo com lançamento existente. Requer conferência do extrato.");

            var now = DateTime.UtcNow;
            if (approve)
            {
                var item = await _context.StoreItems.Find(handle,
                    i => i.Id == redemption.StoreItemId && i.FamilyId == familyId).FirstOrDefaultAsync(ct);
                if (item is null || StoreService.IsRetired(item) || redemption.LegacyScreenTimeMinutes.HasValue)
                    throw new ValidationException("Pedido antigo indisponível. Encerre sem desconto de pontos.");
                if (!item.Active || item.Stock is <= 0 || redemption.Cost < 0)
                    throw new ValidationException("Item indisponível.");
                var balance = await _context.PointTransactions.Aggregate(handle)
                    .Match(t => t.FamilyId == familyId)
                    .Group(t => 1, g => new { Total = g.Sum(t => t.Points) })
                    .FirstOrDefaultAsync(ct);
                var available = balance?.Total ?? 0;
                if (available < redemption.Cost)
                    throw new ValidationException("Saldo de Pacus Points insuficiente.");

                var entry = new PointTransaction
                {
                    Id = ObjectId.GenerateNewId(), FamilyId = familyId, Date = date,
                    TaskId = redemption.Id.ToString(), TaskTitle = redemption.ItemTitle,
                    SourceType = "redemption", SourceId = redemption.Id.ToString(),
                    Type = PointTransactionType.Redemption, Points = -redemption.Cost,
                    BalanceAfter = available - redemption.Cost,
                    ActorId = actorId, ActorRole = UserRole.Adult, CreatedAt = now,
                    Reason = $"Resgate: {redemption.ItemTitle}"
                };
                await _context.PointTransactions.InsertOneAsync(handle, entry, cancellationToken: ct);
                redemption.PointTransactionId = entry.Id;

                if (item.Stock is int stock)
                {
                    item.Stock = stock - 1;
                    if (item.Stock == 0) item.Active = false;
                    item.Version++;
                    item.UpdatedAt = now;
                    await _context.StoreItems.ReplaceOneAsync(handle,
                        i => i.Id == item.Id && i.FamilyId == familyId, item, cancellationToken: ct);
                }
            }

            redemption.Status = approve ? RedemptionStatus.Approved : RedemptionStatus.Rejected;
            redemption.ReviewedBy = actorId;
            redemption.ReviewedAt = now;
            var changed = await _context.Redemptions.ReplaceOneAsync(handle,
                r => r.Id == redemptionId && r.FamilyId == familyId && r.Status == RedemptionStatus.Pending,
                redemption, cancellationToken: ct);
            if (changed.MatchedCount != 1) throw new ConflictException("Este resgate ja foi revisado.");
            await _context.AuditLogs.InsertOneAsync(handle, new AuditLog
            {
                Id = ObjectId.GenerateNewId(), FamilyId = familyId,
                Action = approve ? "redemption.approved" : "redemption.rejected",
                EntityType = "Redemption", EntityId = redemption.Id.ToString(),
                Details = $"Resgate {redemption.Status}: {redemption.ItemTitle} ({redemption.Cost} pontos)",
                ActorId = actorId, ActorRole = UserRole.Adult, CreatedAt = now,
            }, cancellationToken: ct);
            return redemption;
        }, new TransactionOptions(readConcern: ReadConcern.Snapshot, writeConcern: WriteConcern.WMajority));
    }

    public Task<List<Redemption>> GetRedemptionsByItemSinceAsync(ObjectId familyId, ObjectId storeItemId, DateTime sinceUtc) =>
        _context.Redemptions.Find(r =>
                r.FamilyId == familyId &&
                r.StoreItemId == storeItemId &&
                r.RequestedAt >= sinceUtc)
            .ToListAsync();

    public Task<List<Redemption>> GetRedemptionsSinceAsync(ObjectId familyId, DateTime sinceUtc) =>
        _context.Redemptions.Find(r => r.FamilyId == familyId
            && (r.RequestedAt >= sinceUtc
                || (r.ReviewedAt.HasValue && r.ReviewedAt.Value >= sinceUtc)))
            .ToListAsync();

    public Task<List<Redemption>> GetPendingRedemptionsByFamilyAsync(ObjectId familyId) =>
        _context.Redemptions.Find(r =>
                r.FamilyId == familyId &&
                r.Status == RedemptionStatus.Pending)
            .SortBy(r => r.RequestedAt)
            .ToListAsync();

    public Task<List<StoreItem>> GetAllItemsByFamilyAsync(ObjectId familyId) =>
        _context.StoreItems.Find(i => i.FamilyId == familyId)
            .SortBy(i => i.Cost)
            .ToListAsync();

    public Task<List<Redemption>> GetAllRedemptionsByFamilyAsync(ObjectId familyId) =>
        _context.Redemptions.Find(r => r.FamilyId == familyId)
            .SortByDescending(r => r.RequestedAt)
            .ToListAsync();

    public Task DeleteAllItemsByFamilyAsync(ObjectId familyId) =>
        _context.StoreItems.DeleteManyAsync(i => i.FamilyId == familyId);

    public Task DeleteAllRedemptionsByFamilyAsync(ObjectId familyId) =>
        _context.Redemptions.DeleteManyAsync(r => r.FamilyId == familyId);
}
