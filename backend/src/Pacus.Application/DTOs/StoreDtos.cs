using System.Text.Json.Serialization;

namespace Pacus.Application.DTOs;

// Reject obsolete fields rather than silently accepting them as a normal reward.
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public record CreateStoreItemRequest(
    string Title,
    string? Description,
    int Cost,
    string Category,
    string? Icon,
    int? Stock,
    int? DailyLimit = null
);

public record RequestRedemptionRequest(string StoreItemId);

public record SetStoreItemActiveRequest(bool Active);

public record StoreItemResponse(
    string Id,
    string UserId,
    string Title,
    string? Description,
    int Cost,
    string Category,
    string? Icon,
    bool Active,
    int? Stock,
    int? DailyLimit,
    string CreatedBy,
    DateTime CreatedAt,
    DateTime UpdatedAt
);

public record RedemptionResponse(
    string Id,
    string UserId,
    string StoreItemId,
    string ItemTitle,
    int Cost,
    string Status,
    string RequestedBy,
    DateTime RequestedAt,
    string? ReviewedBy,
    DateTime? ReviewedAt
);