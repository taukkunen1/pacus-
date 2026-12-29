using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using MongoDB.Bson;
using Pacus.Api.Auth;
using Pacus.Application.Interfaces;
using Pacus.Application.Services;
using Pacus.Application.Utils;
using Pacus.Domain.Entities;
using Pacus.Domain.Enums;

namespace Pacus.Api.Controllers;

[ApiController]
[Authorize]
[Route("api/v1/pacus/companions/turtle")]
public class CompanionController(
    IPacusRepository pacusRepository,
    IPointTransactionRepository points,
    IDailyRoutineRepository routines,
    IDailyRoutineService routineService,
    IFamilyTimezoneService timezone,
    ICurrentUserService user) : ControllerBase
{
    private const int Cost = 100;

    // The debit is also the ownership record. A stable ID makes retries idempotent.
    private ObjectId PurchaseId => new(SHA256.HashData(
        Encoding.UTF8.GetBytes($"pacus:turtle:{user.FamilyId}"))[..12]);

    [HttpGet]
    public async Task<IActionResult> Get()
    {
        var purchase = await points.GetByIdForFamilyAsync(user.FamilyId, PurchaseId);
        return Ok(await BuildResponseAsync(purchase));
    }

    [HttpPost]
    [RequireRole(UserRole.Adult)]
    public async Task<IActionResult> Purchase()
    {
        var id = PurchaseId;
        var purchase = await points.GetByIdForFamilyAsync(user.FamilyId, id);
        if (purchase is null)
        {
            if (await pacusRepository.GetByFamilyIdAsync(user.FamilyId) is null)
                return NotFound();

            var familyTimezone = await timezone.GetTimezoneAsync(user.FamilyId);
            purchase = await points.CreateAsync(new PointTransaction
            {
                Id = id,
                FamilyId = user.FamilyId,
                Date = TimezoneHelper.GetOperationalDate(familyTimezone),
                TaskId = id.ToString(),
                TaskTitle = "Ovo de tartaruga",
                Type = PointTransactionType.Redemption,
                SourceType = "pet",
                SourceId = id.ToString(),
                Points = -Cost,
                ActorId = user.UserId,
                ActorRole = user.Role,
                CreatedAt = DateTime.UtcNow,
            });
        }

        return Ok(await BuildResponseAsync(purchase));
    }

    private ObjectId EggId => new(SHA256.HashData(
        Encoding.UTF8.GetBytes($"pacus:choice-egg:{user.FamilyId}"))[..12]);

    [HttpPost("~/api/v1/pacus/egg/{species}")]
    public async Task<IActionResult> ChooseEgg(string species)
    {
        var label = species switch
        {
            "dragon" => "Dragão", "dino" => "Dinossauro",
            "penguin" => "Pinguim", "duck" => "Patinho", _ => null
        };
        if (label is null) return BadRequest(new { error = "Escolha um dos quatro ovos." });
        var family = user.FamilyId;
        if (await pacusRepository.GetByFamilyIdAsync(family) is null) return NotFound();
        var date = TimezoneHelper.GetOperationalDate(await timezone.GetTimezoneAsync(family));
        // Same family lock and stable key as turtle adoption. Zero cost, recorded once.
        var choice = await points.CreateAsync(new PointTransaction
        {
            Id = EggId, FamilyId = family, TaskId = EggId.ToString(), Date = date,
            SourceType = "pet-egg", SourceId = species, TaskTitle = $"Ovo de {label}",
            Type = PointTransactionType.Redemption, Points = 0,
            ActorId = user.UserId, ActorRole = user.Role, CreatedAt = DateTime.UtcNow
        });
        if (choice.SourceId != species)
            return Conflict(new { error = "A família já escolheu um ovo." });
        return Ok(await BuildResponseAsync(await points.GetByIdForFamilyAsync(family, PurchaseId)));
    }

    public record PetNameRequest(string? Name);

    [HttpPost("~/api/v1/pacus/names/{pet}")]
    public async Task<IActionResult> Rename(string pet, [FromBody] PetNameRequest request)
    {
        var name = request.Name?.Trim();
        if (string.IsNullOrWhiteSpace(name) || name.Length > 24 || name.Any(char.IsControl))
            return BadRequest(new { error = "Escolha um nome de até 24 caracteres." });
        var family = user.FamilyId;
        if (pet is not ("axolotl" or "turtle" or "companion") ||
            await pacusRepository.GetByFamilyIdAsync(family) is null ||
            (pet == "turtle" && await points.GetByIdForFamilyAsync(family, PurchaseId) is null) ||
            (pet == "companion" && await points.GetByIdForFamilyAsync(family, EggId) is null))
            return NotFound();
        await pacusRepository.SetPetNameAsync(family, pet, name);
        return Ok(new { name });
    }

    private const decimal SnackCost = 0.1m;

    private const int MealLimit = 2;
    private const int SatietySeconds = 12 * 60 * 60;

    // Separate slots from the old once-daily allowance. No historical debit is changed.
    private ObjectId SnackId(string date, int portion) => new(SHA256.HashData(
        Encoding.UTF8.GetBytes($"pacus:meal:{user.FamilyId}:{date}:{portion}"))[..12]);

    private async Task<int> CompanionDaysAsync(PointTransaction? purchase)
    {
        if (purchase is null) return 0;
        var (_, count) = await routines.GetHistoryAsync(
            user.FamilyId, purchase.Date, null, 1, 1);
        return checked((int)count);
    }

    private static bool Hatched(PacusStage stage) =>
        stage is PacusStage.Baby or PacusStage.Young or PacusStage.Adult;

    private async Task<bool> MorningCompleteAsync(string date, string familyTimezone)
    {
        // Include recurring tasks even when the pets page is opened first today.
        var today = await routineService.GetOrCreateTodayAsync(user.FamilyId, familyTimezone);
        return today.Date == date && !today.Tasks.Any(task =>
            task.DeletedAt is null && task.Period == TaskPeriod.Morning &&
            task.Status != TaskItemStatus.Done);
    }

    [HttpPost("~/api/v1/pacus/feed")]
    public async Task<IActionResult> Feed([FromQuery] int portion = 1, [FromQuery] string? day = null)
    {
        var family = user.FamilyId;
        var axolotl = await pacusRepository.GetByFamilyIdAsync(family);
        if (axolotl is null) return NotFound();
        var purchase = await points.GetByIdForFamilyAsync(family, PurchaseId);
        var turtleStage = DayClosingService.DetermineStageFromClosedDays(await CompanionDaysAsync(purchase));
        var egg = await points.GetByIdForFamilyAsync(family, EggId);
        var thirdStage = DayClosingService.DetermineStageFromClosedDays(await CompanionDaysAsync(egg));
        if (!Hatched(axolotl.Stage) && !Hatched(turtleStage) && !Hatched(thirdStage))
            return BadRequest(new { error = "O lanche fica disponível quando o primeiro bichinho nascer." });

        if (portion is < 1 or > MealLimit)
            return BadRequest(new { error = "São dois lanches por dia." });
        var familyTimezone = await timezone.GetTimezoneAsync(family);
        var date = TimezoneHelper.GetOperationalDate(familyTimezone);
        if (day != null && day != date)
            return Conflict(new { error = "O dia mudou. Confira as porções e toque novamente." });
        if (portion == 2 && await points.GetByIdForFamilyAsync(family, SnackId(date, 1)) is null)
            return Conflict(new { error = "Sirva o primeiro lanche antes do segundo." });
        // Old clients omit both query parameters. A retry of a legacy debit is free.
        if (day is null && portion == 1)
        {
            var legacy = new ObjectId(SHA256.HashData(
                Encoding.UTF8.GetBytes($"pacus:snack:{family}:{date}"))[..12]);
            if (await points.GetByIdForFamilyAsync(family, legacy) is not null)
                return Ok(await BuildResponseAsync(purchase));
        }
        if (!await MorningCompleteAsync(date, familyTimezone))
            return Conflict(new { error = "Conclua as tarefas da manhã para liberar o lanche." });

        var id = SnackId(date, portion);
        await points.CreateAsync(new PointTransaction
        {
            Id = id, FamilyId = family, Date = date, TaskId = id.ToString(),
            TaskTitle = $"Lanche dos bichinhos {portion}/{MealLimit}", Type = PointTransactionType.Redemption,
            SourceType = "pet-food", SourceId = id.ToString(), Points = -SnackCost,
            ActorId = user.UserId, ActorRole = user.Role, CreatedAt = DateTime.UtcNow
        });
        return Ok(await BuildResponseAsync(purchase));
    }

    private async Task<object> BuildResponseAsync(PointTransaction? purchase)
    {
        var familyTimezone = await timezone.GetTimezoneAsync(user.FamilyId);
        var date = TimezoneHelper.GetOperationalDate(familyTimezone);
        var morningComplete = await MorningCompleteAsync(date, familyTimezone);
        var meal = await points.LastMealAsync(user.FamilyId);
        var served = await points.GetByIdForFamilyAsync(user.FamilyId, SnackId(date, 2)) is not null ? 2 :
            await points.GetByIdForFamilyAsync(user.FamilyId, SnackId(date, 1)) is not null ? 1 : 0;
        // Older clients only know about the first portion.
        var fedToday = served > 0 || meal?.Date == date;
        var remaining = meal is null ? 0 : Math.Clamp(
            (int)Math.Ceiling((meal.CreatedAt.AddSeconds(SatietySeconds) - DateTime.UtcNow).TotalSeconds), 0, SatietySeconds);
        var choice = await points.GetByIdForFamilyAsync(user.FamilyId, EggId);
        var choiceDays = await CompanionDaysAsync(choice);
        var balance = await points.GetBalanceAsync(user.FamilyId);
        var days = await CompanionDaysAsync(purchase);
        var stage = DayClosingService.DetermineStageFromClosedDays(days);
        return new
        {
            cost = Cost, balance, fedToday, snackCost = SnackCost,
            morningComplete, mealDay = date, mealsServed = served, mealLimit = MealLimit, satietyDuration = SatietySeconds,
            satietySeconds = remaining, hasEaten = meal is not null,
            companion = choice is null ? null : new
            {
                species = choice.SourceId, birthDate = choice.Date, totalClosedDays = choiceDays,
                stage = DayClosingService.DetermineStageFromClosedDays(choiceDays).ToString()
            },
            animal = purchase is null ? null : new
            {
                birthDate = purchase.Date, stage = stage.ToString(),
                totalClosedDays = days, size = DayClosingService.ComputeSize(stage, days)
            }
        };
    }
}
