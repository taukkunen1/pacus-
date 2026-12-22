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

    private const decimal SnackCost = 0.1m;

    private ObjectId SnackId(string date) => new(SHA256.HashData(
        Encoding.UTF8.GetBytes($"pacus:snack:{user.FamilyId}:{date}"))[..12]);

    private async Task<int> TurtleDaysAsync(PointTransaction? purchase)
    {
        if (purchase is null) return 0;
        var (_, count) = await routines.GetHistoryAsync(
            user.FamilyId, purchase.Date, null, 1, 1);
        return checked((int)count);
    }

    private static bool Hatched(PacusStage stage) =>
        stage is PacusStage.Baby or PacusStage.Young or PacusStage.Adult;

    [HttpPost("~/api/v1/pacus/feed")]
    public async Task<IActionResult> Feed()
    {
        var family = user.FamilyId;
        var axolotl = await pacusRepository.GetByFamilyIdAsync(family);
        if (axolotl is null) return NotFound();
        var purchase = await points.GetByIdForFamilyAsync(family, PurchaseId);
        var turtleStage = DayClosingService.DetermineStageFromClosedDays(await TurtleDaysAsync(purchase));
        if (!Hatched(axolotl.Stage) && !Hatched(turtleStage))
            return BadRequest(new { error = "O lanche fica disponível quando o primeiro bichinho nascer." });

        // A single shared portion per family and operational day, even across devices.
        var date = TimezoneHelper.GetOperationalDate(await timezone.GetTimezoneAsync(family));
        var id = SnackId(date);
        await points.CreateAsync(new PointTransaction
        {
            Id = id, FamilyId = family, Date = date, TaskId = id.ToString(),
            TaskTitle = "Lanche dos bichinhos", Type = PointTransactionType.Redemption,
            SourceType = "pet-food", SourceId = id.ToString(), Points = -SnackCost,
            ActorId = user.UserId, ActorRole = user.Role, CreatedAt = DateTime.UtcNow
        });
        return Ok(await BuildResponseAsync(purchase));
    }

    private async Task<object> BuildResponseAsync(PointTransaction? purchase)
    {
        var date = TimezoneHelper.GetOperationalDate(await timezone.GetTimezoneAsync(user.FamilyId));
        var fedToday = await points.GetByIdForFamilyAsync(user.FamilyId, SnackId(date)) is not null;
        var balance = await points.GetBalanceAsync(user.FamilyId);
        var days = await TurtleDaysAsync(purchase);
        var stage = DayClosingService.DetermineStageFromClosedDays(days);
        return new
        {
            cost = Cost, balance, fedToday, snackCost = SnackCost,
            animal = purchase is null ? null : new
            {
                birthDate = purchase.Date, stage = stage.ToString(),
                totalClosedDays = days, size = DayClosingService.ComputeSize(stage, days)
            }
        };
    }
}
