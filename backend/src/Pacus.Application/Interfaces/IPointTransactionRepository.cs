using MongoDB.Bson;
using Pacus.Domain.Entities;

namespace Pacus.Application.Interfaces;

public interface IPointTransactionRepository
{
    Task<PointTransaction> CreateAsync(PointTransaction transaction);
    Task<PointTransaction?> GetByIdForFamilyAsync(ObjectId familyId, ObjectId id);
    Task<PointTransaction?> LastMealAsync(ObjectId familyId);
    Task<decimal> GetBalanceAsync(ObjectId userId);
    Task<int> GetTaskRewardAsync(ObjectId familyId, string taskId);
    Task ReconcileWaterRewardAsync(ObjectId familyId, ObjectId actorId, Pacus.Domain.Enums.UserRole role,
        string date, int goalMl, int rewardPoints);
    Task<decimal> IncreaseBalanceToAsync(ObjectId familyId, ObjectId actorId, int target, string date, string? reason);
    // Migracao idempotente de registros anteriores ao ledger com sourceType/sourceId.
    Task<long> BackfillSourceReferencesAsync();

    // Paginado (achado #4 da auditoria de API de 2026-09-01 -- ver docs/ESTADO_ATUAL.md).
    Task<(List<PointTransaction> Items, long TotalCount)> GetHistoryAsync(ObjectId userId, int page, int pageSize);

    // Todas as transacoes, sem limite, para exportacao de dados (B2).
    Task<List<PointTransaction>> GetAllByFamilyAsync(ObjectId familyId);

    // Remove todas as transacoes da familia -- exclusao de conta (LGPD, item B3).
    Task DeleteAllByFamilyAsync(ObjectId familyId);
}
