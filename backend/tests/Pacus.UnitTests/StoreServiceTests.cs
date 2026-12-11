using MongoDB.Bson;
using Pacus.Application.DTOs;
using Pacus.Application.Services;
using Pacus.Domain.Enums;
using Pacus.UnitTests.Fakes;
using Pacus.Application.Exceptions;

namespace Pacus.UnitTests;

public class StoreServiceTests
{
    private static (StoreService store, FakeStoreRepository storeRepo, FakePointTransactionRepository pointsRepo,
        FakeDailyRoutineRepository routines)
        BuildSystem()
    {
        var storeRepo = new FakeStoreRepository();
        var pointsRepo = new FakePointTransactionRepository();
        var pointsService = new PointsService(pointsRepo);
        var auditLogRepo = new FakeAuditLogRepository();

        // Usado somente quando um item concede tempo de tela (ScreenTimeMinutes) --
        // nenhum teste existente seta esse campo, entao esta dependencia fica ociosa
        // ate os testes novos de "1 hora de tela" que a usam de proposito.
        var routines = new FakeDailyRoutineRepository();
        var dailyRoutineService = new DailyRoutineService(
            routines,
            new FakeTaskTemplateRepository(),
            new FakeTaskEventRepository(),
            new PointsService(new FakePointTransactionRepository()),
            new FakeSettingsRepository());

        var store = new StoreService(
            storeRepo, pointsService, auditLogRepo, dailyRoutineService, new FakeFamilyTimezoneService());
        return (store, storeRepo, pointsRepo, routines);
    }

    private static async Task GivePoints(FakePointTransactionRepository pointsRepo, ObjectId familyId, int amount)
    {
        var pointsService = new PointsService(pointsRepo);
        await pointsService.RecordAsync(familyId, null, "2026-08-24", "seed", "saldo inicial",
            PointTransactionType.Award, amount, familyId, UserRole.Adult);
    }

    [Fact]
    public async Task AprovarResgate_DebitaOSaldoExatamente()
    {
        var (store, storeRepo, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 500);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Carrinho Hot Wheels", null, 300, "toy", null, 1));

        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        Assert.Equal(RedemptionStatus.Pending, redemption.Status);

        var approved = await store.ApproveRedemptionAsync(familyId, redemption.Id.ToString(), familyId);

        Assert.Equal(RedemptionStatus.Approved, approved.Status);
        Assert.Equal(200, await pointsRepo.GetBalanceAsync(familyId)); // 500 - 300
    }

    [Fact]
    public async Task AprovarResgate_SaldoInsuficiente_LancaExcecaoENaoDebitaEstoque()
    {
        var (store, storeRepo, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 100); // menos que o custo do item

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Carrinho Hot Wheels", null, 300, "toy", null, 1));
        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);

        await Assert.ThrowsAsync<ValidationException>(
            () => store.ApproveRedemptionAsync(familyId, redemption.Id.ToString(), familyId));

        Assert.Equal(100, await pointsRepo.GetBalanceAsync(familyId)); // saldo intacto
        var stillItem = await storeRepo.GetItemByIdAsync(item.Id);
        Assert.Equal(1, stillItem!.Stock); // estoque intacto
    }

    [Fact]
    public async Task RejeitarResgate_NaoDebitaPontos()
    {
        var (store, _, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 500);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Passeio em família", null, 100, "activity", null, null));
        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);

        var rejected = await store.RejectRedemptionAsync(familyId, redemption.Id.ToString(), familyId);

        Assert.Equal(RedemptionStatus.Rejected, rejected.Status);
        Assert.Equal(500, await pointsRepo.GetBalanceAsync(familyId));
    }

    [Fact]
    public async Task ResgateJaRevisado_NaoPodeSerRevisadoDeNovo()
    {
        var (store, _, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 500);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Passeio em família", null, 100, "activity", null, null));
        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);

        await store.ApproveRedemptionAsync(familyId, redemption.Id.ToString(), familyId);

        await Assert.ThrowsAsync<ConflictException>(
            () => store.RejectRedemptionAsync(familyId, redemption.Id.ToString(), familyId));
    }

    [Fact]
    public async Task EstoqueFinito_ZeraEDesativaItemAposResgateAprovado()
    {
        var (store, storeRepo, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 1000);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Carrinho Hot Wheels", null, 300, "toy", null, 1));
        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        await store.ApproveRedemptionAsync(familyId, redemption.Id.ToString(), familyId);

        var updatedItem = await storeRepo.GetItemByIdAsync(item.Id);
        Assert.Equal(0, updatedItem!.Stock);
        Assert.False(updatedItem.Active);
    }

    [Fact]
    public async Task EstoqueIlimitado_NaoEDescontadoNemDesativado()
    {
        var (store, storeRepo, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 500);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Passeio em família", null, 100, "activity", null, null));
        var redemption = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        await store.ApproveRedemptionAsync(familyId, redemption.Id.ToString(), familyId);

        var updatedItem = await storeRepo.GetItemByIdAsync(item.Id);
        Assert.Null(updatedItem!.Stock);
        Assert.True(updatedItem.Active);
    }

    [Theory]
    [InlineData("screen_time", null)]
    [InlineData("screen_time", 30)]
    [InlineData("activity", 30)]
    public async Task RecompensasDeTela_NaoPodemSerCriadas(string category, int? minutes)
    {
        var (store, _, _, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await Assert.ThrowsAsync<ValidationException>(() =>
            store.CreateItemAsync(familyId, familyId,
                new CreateStoreItemRequest("Tempo de tela", null, 100,
                    category, null, null, ScreenTimeMinutes: minutes)));
    }

    // Limite diário permanece aplicável às recompensas voluntárias não digitais.
    [Fact]
    public async Task ItemComLimiteDiario_ImpedeSegundoResgateNoMesmoDiaOperacional()
    {
        var (store, _, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 1000);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Passeio em família", null, 100, "activity", null, null, DailyLimit: 1));

        var first = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        Assert.Equal(RedemptionStatus.Pending, first.Status);

        // Nem precisa esperar a revisao do adulto -- a segunda SOLICITACAO no mesmo dia
        // ja e bloqueada, mesmo com a primeira ainda Pending.
        var ex = await Assert.ThrowsAsync<ValidationException>(
            () => store.RequestRedemptionAsync(familyId, familyId, item.Id));
        Assert.Contains("Limite diario", ex.Message);
    }

    [Fact]
    public async Task ItemComLimiteDiario_ResgateRejeitadoNaoContaParaOLimite()
    {
        var (store, _, pointsRepo, _) = BuildSystem();
        var familyId = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, familyId, 1000);

        var item = await store.CreateItemAsync(familyId, familyId,
            new CreateStoreItemRequest("Passeio em família", null, 100, "activity", null, null, DailyLimit: 1));

        var first = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        await store.RejectRedemptionAsync(familyId, first.Id.ToString(), familyId);

        // Rejeitado nao consome a vaga do dia -- uma nova solicitacao deve funcionar.
        var second = await store.RequestRedemptionAsync(familyId, familyId, item.Id);
        Assert.Equal(RedemptionStatus.Pending, second.Status);
    }

    [Fact]
    public async Task LegacyScreenReward_CannotBeRequestedOrApprovedButCanBeRejected()
    {
        var (store, repo, pointsRepo, _) = BuildSystem();
        var family = ObjectId.GenerateNewId();
        await GivePoints(pointsRepo, family, 500);
        var item = await repo.CreateItemAsync(new Pacus.Domain.Entities.StoreItem
        {
            Id = ObjectId.GenerateNewId(), FamilyId = family,
            Title = "Tempo de tela antigo", Category = "screen_time",
            Active = true, Cost = 100, ScreenTimeMinutes = 30,
        });
        await Assert.ThrowsAsync<ValidationException>(() =>
            store.RequestRedemptionAsync(family, family, item.Id));
        await Assert.ThrowsAsync<ValidationException>(() =>
            store.SetItemActiveAsync(family, item.Id.ToString(), true));
        var pending = await repo.CreateRedemptionAsync(new Pacus.Domain.Entities.Redemption
        {
            Id = ObjectId.GenerateNewId(), FamilyId = family, StoreItemId = item.Id,
            ItemTitle = item.Title, Cost = 100, ScreenTimeMinutes = 30,
            RequestedBy = family, Status = RedemptionStatus.Pending,
        });
        await Assert.ThrowsAsync<ValidationException>(() =>
            store.ApproveRedemptionAsync(family, pending.Id.ToString(), family));
        Assert.Equal(500, await pointsRepo.GetBalanceAsync(family));
        Assert.Equal(RedemptionStatus.Rejected,
            (await store.RejectRedemptionAsync(family, pending.Id.ToString(), family)).Status);
        Assert.Equal(500, await pointsRepo.GetBalanceAsync(family));
    }
}
