using MongoDB.Bson;
using Pacus.Application.Exceptions;
using Pacus.Application.Interfaces;
using Pacus.Domain.Entities;
using Pacus.Domain.Enums;

namespace Pacus.UnitTests.Fakes;

// Fakes em memoria — permitem testar os services sem depender de um MongoDB real.

public class FakeDailyRoutineRepository : IDailyRoutineRepository
{
    // Guarda clones (nao a mesma referencia que o service manipula) pra simular o
    // isolamento de um round-trip real com o Mongo -- essencial pra poder testar a
    // concorrencia otimista (achado #5 da auditoria de API de 2026-09-01, ver
    // docs/ESTADO_ATUAL.md e DailyRoutineRepository.UpdateAsync): sem isso, duas
    // "leituras" no teste devolveriam a mesma instancia em memoria e a mutacao de uma
    // apareceria magicamente na outra, o que nunca acontece com o banco de verdade.
    private readonly List<DailyRoutine> _routines = new();

    public Task<DailyRoutine?> GetByUserAndDateAsync(ObjectId userId, string date) =>
        Task.FromResult(
            _routines.FirstOrDefault(
                r => r.FamilyId == userId &&
                     r.Date == date) is { } found
                ? Clone(found)
                : null);

    public Task<DailyRoutine> CreateAsync(
        DailyRoutine routine)
    {
        _routines.Add(Clone(routine));

        return Task.FromResult(routine);
    }

    public Task UpdateAsync(
        DailyRoutine routine)
    {
        var expectedVersion = routine.Version;

        var index =
            _routines.FindIndex(
                r => r.Id == routine.Id && r.Version == expectedVersion);

        if (index < 0)
        {
            throw new ConflictException(
                "Esta rotina foi alterada por outra requisicao enquanto isso era processado. Tente novamente.");
        }

        routine.Version = expectedVersion + 1;
        _routines[index] = Clone(routine);

        return Task.CompletedTask;
    }

    private static DailyRoutine Clone(DailyRoutine source) => new()
    {
        Id = source.Id,
        FamilyId = source.FamilyId,
        Date = source.Date,
        Timezone = source.Timezone,
        Status = source.Status,
        Tasks = source.Tasks.Select(CloneTask).ToList(),
        Stats = new DailyRoutineStats
        {
            Mandatory = new TaskTypeStat { Done = source.Stats.Mandatory.Done, Total = source.Stats.Mandatory.Total },
            Expected = new TaskTypeStat { Done = source.Stats.Expected.Done, Total = source.Stats.Expected.Total },
            Challenge = new TaskTypeStat { Done = source.Stats.Challenge.Done, Total = source.Stats.Challenge.Total },
            PointsEarned = source.Stats.PointsEarned,
            CompletionRate = source.Stats.CompletionRate,
        },
        PointsEarned = source.PointsEarned,
        ClosedAt = source.ClosedAt,
        CreatedAt = source.CreatedAt,
        GameTimerUnlockedAt = source.GameTimerUnlockedAt,
        GameTimerExtraMinutes = source.GameTimerExtraMinutes,
        GameTimerPausedAt = source.GameTimerPausedAt,
        GameTimerPausedMs = source.GameTimerPausedMs,
        GameTimerSessionMinutes = source.GameTimerSessionMinutes,
        GameTimerSessionStartedAt = source.GameTimerSessionStartedAt,
        GameTimerSessionEndsAt = source.GameTimerSessionEndsAt,
        GameTimerSessionRemainingSeconds = source.GameTimerSessionRemainingSeconds,
        Reaction = source.Reaction is null
            ? null
            : new DailyReaction
            {
                Icon = source.Reaction.Icon,
                Message = source.Reaction.Message,
                CreatedBy = source.Reaction.CreatedBy,
                CreatedAt = source.Reaction.CreatedAt,
            },
        GameTimerEnabled = source.GameTimerEnabled,
        GameTimerMinutes = source.GameTimerMinutes,
        Version = source.Version,
        // Autonomia e planejamento (2026-09-10, ver docs/ESTADO_ATUAL.md).
        EveningPlan = source.EveningPlan
            .Select(i => new EveningPlanItem { TaskId = i.TaskId, ApproxLabel = i.ApproxLabel, Order = i.Order })
            .ToList(),
        EveningPlanSetAt = source.EveningPlanSetAt,
    };

    private static DailyTask CloneTask(DailyTask t) => new()
    {
        Id = t.Id,
        TaskTemplateId = t.TaskTemplateId,
        Title = t.Title,
        Description = t.Description,
        Reason = t.Reason,
        Type = t.Type,
        Period = t.Period,
        Order = t.Order,
        Points = t.Points,
        Status = t.Status,
        Options = new List<string>(t.Options),
        SelectedOption = t.SelectedOption,
        CompletedAt = t.CompletedAt,
        CreatedBy = t.CreatedBy,
        Origin = t.Origin,
        DeletedAt = t.DeletedAt,
        CreatedAt = t.CreatedAt,
        UpdatedAt = t.UpdatedAt,
        // Autonomia e planejamento (2026-09-10, ver docs/ESTADO_ATUAL.md).
        MinimumGoalLabel = t.MinimumGoalLabel,
        SupportKind = t.SupportKind,
        SupportSteps = new List<string>(t.SupportSteps),
        CompletedSupportSteps = new List<int>(t.CompletedSupportSteps),
        SupportStartedAt = t.SupportStartedAt,
        SupportPostponedUntil = t.SupportPostponedUntil,
        SupportPostponeCount = t.SupportPostponeCount,
        SupportHelpCount = t.SupportHelpCount,
        Initiative = t.Initiative,
        SkipReason = t.SkipReason,
        SkipReasonNote = t.SkipReasonNote,
    };

    public Task<(List<DailyRoutine> Items, long TotalCount)> GetHistoryAsync(
        ObjectId userId,
        string? from,
        string? to,
        int page,
        int pageSize)
    {
        var query =
            _routines.Where(
                r =>
                    r.FamilyId == userId &&
                    r.Status == RoutineStatus.Closed);

        if (from is not null)
        {
            query =
                query.Where(
                    r =>
                        string.Compare(
                            r.Date,
                            from,
                            StringComparison.Ordinal) >= 0);
        }

        if (to is not null)
        {
            query =
                query.Where(
                    r =>
                        string.Compare(
                            r.Date,
                            to,
                            StringComparison.Ordinal) <= 0);
        }

        var ordered =
            query
                .OrderByDescending(
                    r => r.Date)
                .ToList();

        var page_ =
            ordered
                .Skip((page - 1) * pageSize)
                .Take(pageSize)
                .Select(Clone)
                .ToList();

        return Task.FromResult((page_, (long)ordered.Count));
    }

    public Task<DailyRoutine?> GetLatestOpenAsync(
        ObjectId userId) =>
        Task.FromResult(
            _routines
                .Where(
                    r =>
                        r.FamilyId == userId &&
                        r.Status == RoutineStatus.Open)
                .OrderByDescending(
                    r => r.Date)
                .FirstOrDefault() is { } found
                ? Clone(found)
                : null);

    public async Task<List<DailyRoutine>> GetRecentForSuggestionsAsync(ObjectId familyId, int limit) =>
        (await GetAllByFamilyAsync(familyId)).Where(r => r.Status != RoutineStatus.Planned)
            .OrderByDescending(r => r.Date).Take(Math.Clamp(limit, 1, 30)).ToList();

    public Task<List<DailyRoutine>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _routines
                .Where(r => r.FamilyId == familyId)
                .OrderByDescending(r => r.Date)
                .Select(Clone)
                .ToList());

    public Task DeleteAllByFamilyAsync(
        ObjectId familyId)
    {
        _routines.RemoveAll(r => r.FamilyId == familyId);

        return Task.CompletedTask;
    }
}

public class FakeTaskTemplateRepository
    : ITaskTemplateRepository
{
    private readonly List<TaskTemplate> _templates;

    public FakeTaskTemplateRepository(
        List<TaskTemplate>? seed = null)
    {
        _templates = seed ?? new();
    }

    public Task<List<TaskTemplate>> GetActiveByUserAsync(
        ObjectId userId) =>
        Task.FromResult(
            _templates
                .Where(
                    t =>
                        t.FamilyId == userId &&
                        t.Active &&
                        t.DeletedAt is null)
                .OrderBy(
                    t => t.Order)
                .ToList());

    public Task<TaskTemplate?> GetByIdAsync(
        ObjectId id) =>
        Task.FromResult(
            _templates.FirstOrDefault(
                t => t.Id == id));

    public Task<TaskTemplate> CreateAsync(
        TaskTemplate template)
    {
        _templates.Add(template);

        return Task.FromResult(template);
    }

    public Task UpdateAsync(
        TaskTemplate template)
    {
        var index =
            _templates.FindIndex(
                t => t.Id == template.Id);

        if (index >= 0)
        {
            _templates[index] = template;
        }

        return Task.CompletedTask;
    }

    public Task SoftDeleteAsync(
        ObjectId id)
    {
        var template =
            _templates.FirstOrDefault(
                t => t.Id == id);

        if (template is not null)
        {
            template.Active = false;
            template.DeletedAt = DateTime.UtcNow;
        }

        return Task.CompletedTask;
    }

    public Task ActivateAsync(
        ObjectId id)
    {
        var template =
            _templates.FirstOrDefault(
                t => t.Id == id);

        if (template is not null)
        {
            template.Active = true;
            template.DeletedAt = null;
            template.UpdatedAt = DateTime.UtcNow;
        }

        return Task.CompletedTask;
    }

    public Task<List<TaskTemplate>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _templates
                .Where(t => t.FamilyId == familyId)
                .OrderBy(t => t.Order)
                .ToList());

    public Task DeleteAllByFamilyAsync(
        ObjectId familyId)
    {
        _templates.RemoveAll(t => t.FamilyId == familyId);

        return Task.CompletedTask;
    }
}

public class FakePointTransactionRepository
    : IPointTransactionRepository
{
    public readonly List<PointTransaction> Transactions = new();

    public Task<int> GetTaskRewardAsync(ObjectId familyId, string taskId) =>
        Task.FromResult((int)Transactions.Where(t => t.FamilyId == familyId && t.TaskId == taskId &&
            (t.Type == PointTransactionType.Award || t.Type == PointTransactionType.Reversal)).Sum(t => t.Points));

    // Water reconciliation is exercised against the real Mongo integration fixture.
    public Task ReconcileWaterRewardAsync(ObjectId familyId, ObjectId actorId, UserRole role,
        string date, int goalMl, int rewardPoints) => throw new NotSupportedException();

    public async Task<decimal> IncreaseBalanceToAsync(ObjectId familyId, ObjectId actorId, int target, string date, string? reason)
    {
        var current = await GetBalanceAsync(familyId);
        if (target < 0 || target < current)
            throw new Pacus.Application.Exceptions.ValidationException("O saldo manual só pode aumentar.");
        if (target != current)
            await CreateAsync(new PointTransaction { Id = ObjectId.GenerateNewId(), FamilyId = familyId,
                Date = date, Points = target - current, BalanceAfter = target, Type = PointTransactionType.Adjustment,
                ActorId = actorId, ActorRole = UserRole.Adult, Reason = reason });
        return target;
    }

    public Task<PointTransaction> CreateAsync(
        PointTransaction transaction)
    {
        Transactions.Add(transaction);

        return Task.FromResult(transaction);
    }

    public Task<long> BackfillSourceReferencesAsync()
    {
        long changed = 0;
        foreach (var t in Transactions.Where(t =>
                     string.IsNullOrWhiteSpace(t.SourceType) ||
                     string.IsNullOrWhiteSpace(t.SourceId)))
        {
            t.SourceType = t.Type switch
            {
                PointTransactionType.Redemption => "redemption",
                PointTransactionType.Adjustment => "adjustment",
                _ => "task",
            };
            t.SourceId = string.IsNullOrWhiteSpace(t.TaskId) ? t.Id.ToString() : t.TaskId;
            changed++;
        }
        return Task.FromResult(changed);
    }

    public Task<PointTransaction?> GetByIdForFamilyAsync(ObjectId familyId, ObjectId id) =>
        Task.FromResult(Transactions.FirstOrDefault(entry => entry.FamilyId == familyId && entry.Id == id));

    public Task<PointTransaction?> LastMealAsync(ObjectId familyId) =>
        Task.FromResult(Transactions.Where(x => x.FamilyId == familyId && x.SourceType == "pet-food")
            .OrderByDescending(x => x.CreatedAt).FirstOrDefault());

    public Task<decimal> GetBalanceAsync(
        ObjectId userId) =>
        Task.FromResult(
            Transactions
                .Where(
                    t => t.FamilyId == userId)
                .Sum(
                    t => t.Points));

    public Task<(List<PointTransaction> Items, long TotalCount)> GetHistoryAsync(
        ObjectId userId,
        int page,
        int pageSize)
    {
        var ordered =
            Transactions
                .Where(
                    t => t.FamilyId == userId)
                .OrderByDescending(
                    t => t.CreatedAt)
                .ToList();

        var page_ =
            ordered
                .Skip((page - 1) * pageSize)
                .Take(pageSize)
                .ToList();

        return Task.FromResult((page_, (long)ordered.Count));
    }

    public Task<List<PointTransaction>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            Transactions
                .Where(t => t.FamilyId == familyId)
                .OrderByDescending(t => t.CreatedAt)
                .ToList());

    public Task DeleteAllByFamilyAsync(
        ObjectId familyId)
    {
        Transactions.RemoveAll(t => t.FamilyId == familyId);

        return Task.CompletedTask;
    }
}

public class FakeTaskEventRepository
    : ITaskEventRepository
{
    public readonly List<TaskEvent> Events = new();

    public Task<TaskEvent> CreateAsync(
        TaskEvent taskEvent)
    {
        Events.Add(taskEvent);

        return Task.FromResult(taskEvent);
    }

    public Task<List<TaskEvent>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            Events
                .Where(e => e.UserId == familyId)
                .OrderByDescending(e => e.CreatedAt)
                .ToList());

    public Task DeleteAllByFamilyAsync(
        ObjectId familyId)
    {
        Events.RemoveAll(e => e.UserId == familyId);

        return Task.CompletedTask;
    }
}

public class FakePacusRepository
    : IPacusRepository
{
    private readonly List<Pacus.Domain.Entities.Pacus> _pacus =
        new();

    public Task<Pacus.Domain.Entities.Pacus?> GetByFamilyIdAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _pacus.FirstOrDefault(
                p => p.FamilyId == familyId));

    public Task<Pacus.Domain.Entities.Pacus> CreateAsync(
        Pacus.Domain.Entities.Pacus pacus)
    {
        _pacus.Add(pacus);

        return Task.FromResult(pacus);
    }

    public async Task SetPetNameAsync(ObjectId familyId, string pet, string name)
    {
        var current = (await GetByFamilyIdAsync(familyId))!;
        if (pet == "axolotl") current.Name = name;
        else if (pet == "turtle") current.TurtleName = name;
        else current.CompanionName = name;
    }

    public Task UpdateAsync(
        Pacus.Domain.Entities.Pacus pacus)
    {
        var index =
            _pacus.FindIndex(
                p => p.Id == pacus.Id);

        if (index >= 0)
        {
            _pacus[index] = pacus;
        }

        return Task.CompletedTask;
    }

    public Task<bool> TryApplyGrowthAsync(
        ObjectId familyId,
        string date,
        int totalClosedDays,
        PacusStage stage,
        double size,
        PacusStageHistoryEntry? historyEntry,
        DateTime updatedAt)
    {
        var pacus = _pacus.FirstOrDefault(p => p.FamilyId == familyId);
        if (pacus is null || pacus.LastGrowthDate == date)
            return Task.FromResult(false);

        pacus.TotalClosedDays = totalClosedDays;
        pacus.Stage = stage;
        pacus.Size = size;
        pacus.LastGrowthDate = date;
        pacus.UpdatedAt = updatedAt;
        if (historyEntry is not null)
            pacus.StageHistory.Add(historyEntry);
        return Task.FromResult(true);
    }

    public Task DeleteByFamilyIdAsync(
        ObjectId familyId)
    {
        _pacus.RemoveAll(p => p.FamilyId == familyId);

        return Task.CompletedTask;
    }
}

public class FakePacusGrowthRepository
    : IPacusGrowthRepository
{
    public readonly List<PacusGrowthLog> Logs = new();

    public Task<PacusGrowthLog?> GetByUserAndDateAsync(
        ObjectId userId,
        string date) =>
        Task.FromResult(
            Logs.FirstOrDefault(
                l =>
                    l.UserId == userId &&
                    l.Date == date));

    public Task<PacusGrowthLog> CreateAsync(
        PacusGrowthLog log)
    {
        // Simula o indice unico {userId, date} do Mongo.
        if (Logs.Any(
            l =>
                l.UserId == log.UserId &&
                l.Date == log.Date))
        {
            return Task.FromResult(
                Logs.First(
                    l =>
                        l.UserId == log.UserId &&
                        l.Date == log.Date));
        }

        Logs.Add(log);

        return Task.FromResult(log);
    }

    public Task<List<PacusGrowthLog>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            Logs
                .Where(l => l.UserId == familyId)
                .OrderByDescending(l => l.Date)
                .ToList());

    public Task DeleteAllByFamilyAsync(
        ObjectId familyId)
    {
        Logs.RemoveAll(l => l.UserId == familyId);

        return Task.CompletedTask;
    }
}

public class FakeSettingsRepository
    : ISettingsRepository
{
    private Settings? _settings;

    public FakeSettingsRepository(
        Settings? seed = null)
    {
        _settings = seed;
    }

    public Task<Settings?> GetByUserIdAsync(
        ObjectId userId) =>
        Task.FromResult(_settings);

    public Task UpsertAsync(
        Settings settings)
    {
        _settings = settings;

        return Task.CompletedTask;
    }

    public Task DeleteByFamilyIdAsync(
        ObjectId familyId)
    {
        if (_settings is not null && _settings.FamilyId == familyId)
        {
            _settings = null;
        }

        return Task.CompletedTask;
    }
}

public class FakeStoreRepository
    : IStoreRepository
{
    private readonly List<StoreItem> _items = new();
    private readonly List<Redemption> _redemptions = new();
    public FakePointTransactionRepository? ReviewPoints { get; set; }
    public FakeAuditLogRepository? ReviewAudit { get; set; }

    public async Task<Redemption> ReviewAsync(ObjectId familyId, ObjectId redemptionId, ObjectId actorId, bool approve, string date)
    {
        var redemption = _redemptions.SingleOrDefault(r => r.Id == redemptionId && r.FamilyId == familyId)
            ?? throw new Pacus.Application.Exceptions.NotFoundException("Resgate nao encontrado.");
        if (redemption.Status != RedemptionStatus.Pending)
            throw new Pacus.Application.Exceptions.ConflictException("Este resgate ja foi revisado.");
        if (approve)
        {
            var item = _items.SingleOrDefault(i => i.Id == redemption.StoreItemId && i.FamilyId == familyId);
            if (item is null || Pacus.Application.Services.StoreService.IsRetired(item) ||
                redemption.LegacyScreenTimeMinutes.HasValue || !item.Active || item.Stock is <= 0 || redemption.Cost < 0)
                throw new Pacus.Application.Exceptions.ValidationException("Item indisponível.");
            var points = ReviewPoints ?? throw new InvalidOperationException("Configure fake points.");
            var balance = await points.GetBalanceAsync(familyId);
            if (balance < redemption.Cost)
                throw new Pacus.Application.Exceptions.ValidationException("Saldo insuficiente.");
            await new Pacus.Application.Services.PointsService(points).RecordAsync(
                familyId, null, date, redemptionId.ToString(), redemption.ItemTitle,
                PointTransactionType.Redemption, -redemption.Cost, actorId, UserRole.Adult);
            if (item.Stock is int stock)
            {
                item.Stock = stock - 1;
                if (item.Stock == 0) item.Active = false;
            }
        }
        redemption.Status = approve ? RedemptionStatus.Approved : RedemptionStatus.Rejected;
        redemption.ReviewedAt = DateTime.UtcNow;
        redemption.ReviewedBy = actorId;
        if (ReviewAudit is not null)
            await ReviewAudit.CreateAsync(new AuditLog { FamilyId = familyId, ActorId = actorId,
                Action = approve ? "redemption.approved" : "redemption.rejected", EntityId = redemption.Id.ToString() });
        return redemption;
    }

    public Task<List<StoreItem>> GetActiveItemsAsync(
        ObjectId userId) =>
        Task.FromResult(
            _items
                .Where(
                    i =>
                        i.FamilyId == userId &&
                        i.Active)
                .OrderBy(
                    i => i.Cost)
                .ToList());

    public Task<StoreItem?> GetItemByIdAsync(
        ObjectId id) =>
        Task.FromResult(
            _items.FirstOrDefault(
                i => i.Id == id));

    public Task<StoreItem> CreateItemAsync(
        StoreItem item)
    {
        _items.Add(item);

        return Task.FromResult(item);
    }

    public Task UpdateItemAsync(
        StoreItem item)
    {
        var index =
            _items.FindIndex(
                i => i.Id == item.Id);

        if (index >= 0)
        {
            _items[index] = item;
        }

        return Task.CompletedTask;
    }

    public Task<Redemption?> GetRedemptionByIdAsync(
        ObjectId id) =>
        Task.FromResult(
            _redemptions.FirstOrDefault(
                r => r.Id == id));

    public Task<Redemption> CreateRedemptionAsync(
        Redemption redemption)
    {
        _redemptions.Add(redemption);

        return Task.FromResult(redemption);
    }

    public Task UpdateRedemptionAsync(
        Redemption redemption)
    {
        var index =
            _redemptions.FindIndex(
                r => r.Id == redemption.Id);

        if (index >= 0)
        {
            _redemptions[index] = redemption;
        }

        return Task.CompletedTask;
    }

    public Task<List<Redemption>> GetRedemptionsByItemSinceAsync(
        ObjectId familyId, ObjectId storeItemId, DateTime sinceUtc) =>
        Task.FromResult(
            _redemptions
                .Where(
                    r =>
                        r.FamilyId == familyId &&
                        r.StoreItemId == storeItemId &&
                        r.RequestedAt >= sinceUtc)
                .ToList());

    public Task<List<Redemption>> GetRedemptionsSinceAsync(
        ObjectId familyId, DateTime sinceUtc) =>
        Task.FromResult(
            _redemptions
                .Where(r => r.FamilyId == familyId
                    && (r.RequestedAt >= sinceUtc
                        || (r.ReviewedAt.HasValue && r.ReviewedAt.Value >= sinceUtc)))
                .ToList());

    public Task<List<Redemption>> GetPendingRedemptionsByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _redemptions
                .Where(
                    r =>
                        r.FamilyId == familyId &&
                        r.Status == RedemptionStatus.Pending)
                .OrderBy(r => r.RequestedAt)
                .ToList());

    public Task<List<StoreItem>> GetAllItemsByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _items
                .Where(i => i.FamilyId == familyId)
                .OrderBy(i => i.Cost)
                .ToList());

    public Task<List<Redemption>> GetAllRedemptionsByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            _redemptions
                .Where(r => r.FamilyId == familyId)
                .OrderByDescending(r => r.RequestedAt)
                .ToList());

    public Task DeleteAllItemsByFamilyAsync(
        ObjectId familyId)
    {
        _items.RemoveAll(i => i.FamilyId == familyId);

        return Task.CompletedTask;
    }

    public Task DeleteAllRedemptionsByFamilyAsync(
        ObjectId familyId)
    {
        _redemptions.RemoveAll(r => r.FamilyId == familyId);

        return Task.CompletedTask;
    }
}

public class FakeAuditLogRepository
    : IAuditLogRepository
{
    public readonly List<AuditLog> Logs = new();

    public Task<AuditLog> CreateAsync(
        AuditLog log)
    {
        Logs.Add(log);

        return Task.FromResult(log);
    }

    public Task<List<AuditLog>> GetAllByFamilyAsync(
        ObjectId familyId) =>
        Task.FromResult(
            Logs
                .Where(l => l.FamilyId == familyId)
                .OrderByDescending(l => l.CreatedAt)
                .ToList());

    public Task AnonymizeByFamilyAsync(
        ObjectId familyId,
        DateTime purgeAt)
    {
        foreach (var log in Logs.Where(l => l.FamilyId == familyId))
        {
            log.ActorId = ObjectId.Empty;
            log.Anonymized = true;
            log.PurgeAt = purgeAt;
        }

        return Task.CompletedTask;
    }
}

public class FakeUserRepository : IUserRepository
{
    public readonly List<User> Users = new();

    public Task<User?> GetByIdAsync(ObjectId id) =>
        Task.FromResult(Users.FirstOrDefault(u => u.Id == id));

    public Task<User?> GetByEmailAsync(string email) =>
        Task.FromResult(Users.FirstOrDefault(u => u.Email == email));

    public Task<User> CreateAsync(User user)
    {
        Users.Add(user);
        return Task.FromResult(user);
    }

    public Task UpdateAsync(User user)
    {
        var index = Users.FindIndex(u => u.Id == user.Id);
        if (index >= 0)
        {
            user.SessionVersion = Guid.NewGuid().ToString("N");
            Users[index] = user;
        }
        return Task.CompletedTask;
    }

    public Task RevokeSessionsAsync(ObjectId id)
    {
        var user = Users.FirstOrDefault(u => u.Id == id);
        if (user is not null) user.SessionVersion = Guid.NewGuid().ToString("N");
        return Task.CompletedTask;
    }

    public Task<List<User>> GetByFamilyAndRoleAsync(ObjectId familyId, UserRole role) =>
        Task.FromResult(Users.Where(u => u.FamilyId == familyId && u.Role == role).ToList());

    public Task<List<User>> GetByFamilyCodeAsync(string familyCode) =>
        Task.FromResult(Users.Where(u => u.FamilyCode == familyCode).ToList());

    public Task<List<User>> GetByFamilyAsync(ObjectId familyId) =>
        Task.FromResult(Users.Where(u => u.FamilyId == familyId).ToList());

    public Task UpdateFamilyCodeForFamilyAsync(ObjectId familyId, string familyCode)
    {
        foreach (var member in Users.Where(u => u.FamilyId == familyId))
        {
            member.FamilyCode = familyCode;
            member.UpdatedAt = DateTime.UtcNow;
        }
        return Task.CompletedTask;
    }

    public Task UpdateTimezoneForFamilyAsync(ObjectId familyId, string timezone)
    {
        foreach (var member in Users.Where(u => u.FamilyId == familyId))
        {
            member.Timezone = timezone;
            member.UpdatedAt = DateTime.UtcNow;
        }
        return Task.CompletedTask;
    }

    public Task DeleteAllByFamilyAsync(ObjectId familyId)
    {
        Users.RemoveAll(u => u.FamilyId == familyId);
        return Task.CompletedTask;
    }
}

// Fake burro (nao faz hash de verdade) -- os testes que usam isto so precisam
// verificar/gravar consistentemente entre Hash() e Verify(), nunca a forca
// criptografica real (isso e coberto por PasswordHasherTests, se/quando
// existir, contra a implementacao real de Pacus.Infrastructure). Evita a
// camada de testes unitarios depender do projeto Infrastructure so por causa
// disto.
public class FakePasswordHasher : IPasswordHasher
{
    public string Hash(string plainText) => $"fake-hash:{plainText}";

    public bool Verify(string hash, string plainText) => hash == $"fake-hash:{plainText}";
}
