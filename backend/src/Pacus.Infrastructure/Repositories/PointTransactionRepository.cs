using MongoDB.Bson;
using MongoDB.Driver;
using Pacus.Application.Interfaces;
using Pacus.Application.Exceptions;
using Pacus.Domain.Enums;
using Pacus.Domain.Entities;
using Pacus.Infrastructure.Mongo;

namespace Pacus.Infrastructure.Repositories;

public class PointTransactionRepository : IPointTransactionRepository
{
    private readonly MongoDbContext _context;

    public PointTransactionRepository(MongoDbContext context) => _context = context;

    public async Task<PointTransaction> CreateAsync(PointTransaction transaction)
    {
        if (transaction.Type != PointTransactionType.Redemption || (transaction.Points >= 0 && transaction.SourceType != "pet-egg"))
        {
            await _context.PointTransactions.InsertOneAsync(transaction);
            return transaction;
        }

        using var session = await _context.Database.Client.StartSessionAsync();
        return await session.WithTransactionAsync(async (handle, cancellationToken) =>
        {
            // Serialize family purchases, including existing store redemptions.
            var lockResult = await _context.Pacus.UpdateOneAsync(handle,
                pet => pet.FamilyId == transaction.FamilyId,
                Builders<Domain.Entities.Pacus>.Update.Inc(pet => pet.WalletSpendVersion, 1),
                cancellationToken: cancellationToken);

            if (lockResult.MatchedCount != 1) throw new ConflictException("Carteira indisponível.");
            if (transaction.SourceType is "pet" or "pet-food" or "pet-egg")
            {
                var existing = await _context.PointTransactions
                    .Find(handle, entry => entry.Id == transaction.Id &&
                        entry.FamilyId == transaction.FamilyId)
                    .FirstOrDefaultAsync(cancellationToken);
                if (existing is not null) return existing;
            }

            var balance = await _context.PointTransactions.Aggregate(handle)
                .Match(entry => entry.FamilyId == transaction.FamilyId)
                .Group(entry => 1, group => new { Total = group.Sum(entry => entry.Points) })
                .FirstOrDefaultAsync(cancellationToken);

            var available = balance?.Total ?? 0;
            if (transaction.Points < 0 && available < -transaction.Points)
                throw new ValidationException("Saldo de Pacus Points insuficiente.");

            transaction.BalanceAfter = available + transaction.Points;
            await _context.PointTransactions.InsertOneAsync(handle, transaction,
                cancellationToken: cancellationToken);
            return transaction;
        });
    }

    public async Task<int> GetTaskRewardAsync(ObjectId familyId, string taskId)
    {
        var reward = await _context.PointTransactions.Aggregate()
            .Match(t => t.FamilyId == familyId && t.TaskId == taskId &&
                (t.Type == PointTransactionType.Award || t.Type == PointTransactionType.Reversal))
            .Group(t => 1, g => new { Total = g.Sum(t => t.Points) }).FirstOrDefaultAsync();
        return checked((int)(reward?.Total ?? 0));
    }

    public async Task ReconcileWaterRewardAsync(ObjectId familyId, ObjectId actorId, UserRole role,
        string date, int goalMl, int rewardPoints)
    {
        using var session = await _context.Database.Client.StartSessionAsync();
        await session.WithTransactionAsync(async (handle, ct) =>
        {
            var wallet = await _context.Pacus.UpdateOneAsync(handle, p => p.FamilyId == familyId,
                Builders<Domain.Entities.Pacus>.Update.Inc(p => p.WalletSpendVersion, 1), cancellationToken: ct);
            if (wallet.MatchedCount != 1) throw new ConflictException("Carteira indisponível.");
            var total = await _context.WaterIntakes.Aggregate(handle)
                .Match(x => x.FamilyId == familyId && x.ActorId == actorId && x.Date == date)
                .Group(x => 1, g => new { Total = g.Sum(x => x.AmountMl) }).FirstOrDefaultAsync(ct);
            var taskId = $"water:{actorId}:{date}";
            var reward = await _context.PointTransactions.Aggregate(handle)
                .Match(t => t.FamilyId == familyId && t.TaskId == taskId &&
                    (t.Type == PointTransactionType.Award || t.Type == PointTransactionType.Reversal))
                .Group(t => 1, g => new { Total = g.Sum(t => t.Points) }).FirstOrDefaultAsync(ct);
            var effective = reward?.Total ?? 0;
            var reached = (total?.Total ?? 0) >= goalMl;
            if (effective < 0) throw new ConflictException("Registro antigo de hidratação requer conferência do extrato.");
            var delta = reached ? (effective == 0 ? rewardPoints : 0) : (effective > 0 ? -effective : 0);
            if (delta == 0) return true;
            var balance = await _context.PointTransactions.Aggregate(handle).Match(t => t.FamilyId == familyId)
                .Group(t => 1, g => new { Total = g.Sum(t => t.Points) }).FirstOrDefaultAsync(ct);
            await _context.PointTransactions.InsertOneAsync(handle, new PointTransaction
            {
                Id = ObjectId.GenerateNewId(), FamilyId = familyId, Date = date,
                TaskId = taskId, TaskTitle = "Meta de hidratação", SourceType = "task", SourceId = taskId,
                Type = delta > 0 ? PointTransactionType.Award : PointTransactionType.Reversal,
                Points = delta, BalanceAfter = (balance?.Total ?? 0) + delta,
                ActorId = actorId, ActorRole = role, CreatedAt = DateTime.UtcNow,
                Reason = delta > 0 ? "Meta diária registrada" : "Correção de registro desfeito"
            }, cancellationToken: ct);
            return true;
        }, new TransactionOptions(readConcern: ReadConcern.Snapshot, writeConcern: WriteConcern.WMajority));
    }

    public async Task<decimal> IncreaseBalanceToAsync(ObjectId familyId, ObjectId actorId, int target, string date, string? reason)
    {
        using var session = await _context.Database.Client.StartSessionAsync();
        return await session.WithTransactionAsync(async (handle, ct) =>
        {
            var wallet = await _context.Pacus.UpdateOneAsync(handle, p => p.FamilyId == familyId,
                Builders<Domain.Entities.Pacus>.Update.Inc(p => p.WalletSpendVersion, 1),
                cancellationToken: ct);
            if (wallet.MatchedCount != 1) throw new ConflictException("Carteira indisponível.");
            var balance = await _context.PointTransactions.Aggregate(handle)
                .Match(t => t.FamilyId == familyId)
                .Group(t => 1, g => new { Total = g.Sum(t => t.Points) })
                .FirstOrDefaultAsync(ct);
            var current = balance?.Total ?? 0;
            if (target < 0 || target < current)
                throw new ValidationException("O saldo manual só pode aumentar. Pontos conquistados não podem ser retirados como punição.");
            var delta = (long)target - current;
            if (delta > int.MaxValue) throw new ValidationException("Acréscimo de pontos acima do limite.");
            if (delta == 0) return current;
            var now = DateTime.UtcNow;
            var id = ObjectId.GenerateNewId();
            await _context.PointTransactions.InsertOneAsync(handle, new PointTransaction
            {
                Id = id, FamilyId = familyId, Date = date, TaskId = "manual-adjustment",
                TaskTitle = "Acréscimo manual de saldo", Type = PointTransactionType.Adjustment,
                SourceType = "adjustment", SourceId = id.ToString(), Points = delta,
                BalanceAfter = target, ActorId = actorId, ActorRole = UserRole.Adult,
                CreatedAt = now, Reason = reason ?? "Acréscimo manual de saldo"
            }, cancellationToken: ct);
            await _context.AuditLogs.InsertOneAsync(handle, new AuditLog
            {
                Id = ObjectId.GenerateNewId(), FamilyId = familyId, Action = "points.manual_adjustment",
                EntityType = "PointsBalance", EntityId = familyId.ToString(),
                Details = $"Saldo: {current} -> {target} (delta {delta}, motivo: {reason ?? "nao informado"})",
                ActorId = actorId, ActorRole = UserRole.Adult, CreatedAt = now
            }, cancellationToken: ct);
            return (decimal)target;
        }, new TransactionOptions(readConcern: ReadConcern.Snapshot, writeConcern: WriteConcern.WMajority));
    }

    public Task<PointTransaction?> GetByIdForFamilyAsync(ObjectId familyId, ObjectId id) =>
        _context.PointTransactions.Find(entry => entry.FamilyId == familyId && entry.Id == id)
            .FirstOrDefaultAsync();

    public async Task<long> BackfillSourceReferencesAsync()
    {
        var filter = Builders<PointTransaction>.Filter.Or(
            Builders<PointTransaction>.Filter.Eq(t => t.SourceType, string.Empty),
            Builders<PointTransaction>.Filter.Exists("sourceType", false),
            Builders<PointTransaction>.Filter.Eq(t => t.SourceId, string.Empty),
            Builders<PointTransaction>.Filter.Exists("sourceId", false));

        var legacy = await _context.PointTransactions.Find(filter).ToListAsync();
        if (legacy.Count == 0) return 0;

        var writes = legacy.Select(t =>
        {
            var sourceType = t.Type switch
            {
                Domain.Enums.PointTransactionType.Redemption => "redemption",
                Domain.Enums.PointTransactionType.Adjustment => "adjustment",
                _ => "task",
            };
            var sourceId = string.IsNullOrWhiteSpace(t.TaskId) ? t.Id.ToString() : t.TaskId;
            return (WriteModel<PointTransaction>)new UpdateOneModel<PointTransaction>(
                Builders<PointTransaction>.Filter.Eq(x => x.Id, t.Id),
                Builders<PointTransaction>.Update
                    .Set(x => x.SourceType, sourceType)
                    .Set(x => x.SourceId, sourceId));
        }).ToList();

        var result = await _context.PointTransactions.BulkWriteAsync(writes);
        return result.ModifiedCount;
    }

    // Fonte da verdade: soma de todos os deltas. balanceAfter em cada doc e so um snapshot de leitura rapida.
    //
    // Antes carregava TODAS as transacoes da familia pra memoria pra somar em C#
    // (revisao de melhorias, 2026-09-10) -- uma familia com anos de historico ia
    // trazer milhares de documentos so pra calcular um numero, numa chamada que
    // acontece a cada conclusao de tarefa e a cada consulta de saldo. Agrega no
    // proprio Mongo ($match + $group/$sum): so o total viaja pela rede.
    public Task<PointTransaction?> LastMealAsync(ObjectId familyId) =>
        _context.PointTransactions.Find(x => x.FamilyId == familyId && x.SourceType == "pet-food")
            .SortByDescending(x => x.CreatedAt).FirstOrDefaultAsync();

    public async Task<decimal> GetBalanceAsync(ObjectId userId)
    {
        var result = await _context.PointTransactions
            .Aggregate()
            .Match(t => t.FamilyId == userId)
            .Group(t => 1, g => new { Total = g.Sum(t => t.Points) })
            .FirstOrDefaultAsync();

        return result?.Total ?? 0;
    }

    // Paginado (achado #4 da auditoria de API de 2026-09-01 -- ver docs/ESTADO_ATUAL.md):
    // antes tinha um limit=100 fixo sem jeito de ver o resto do extrato. TotalCount vem de
    // uma segunda query (CountDocumentsAsync) -- o Mongo nao devolve isso de graca junto
    // com Skip/Limit.
    public async Task<(List<PointTransaction> Items, long TotalCount)> GetHistoryAsync(
        ObjectId userId, int page, int pageSize)
    {
        var filter = Builders<PointTransaction>.Filter.Eq(t => t.FamilyId, userId);

        var countTask = _context.PointTransactions.CountDocumentsAsync(filter);
        var itemsTask = _context.PointTransactions.Find(filter)
            .SortByDescending(t => t.CreatedAt)
            .Skip((page - 1) * pageSize)
            .Limit(pageSize)
            .ToListAsync();

        await Task.WhenAll(countTask, itemsTask);
        return (await itemsTask, await countTask);
    }

    public Task<List<PointTransaction>> GetAllByFamilyAsync(ObjectId familyId) =>
        _context.PointTransactions.Find(t => t.FamilyId == familyId)
            .SortByDescending(t => t.CreatedAt)
            .ToListAsync();

    public Task DeleteAllByFamilyAsync(ObjectId familyId) =>
        _context.PointTransactions.DeleteManyAsync(t => t.FamilyId == familyId);
}
