using MongoDB.Bson;
using Pacus.Application.Exceptions;
using MongoDB.Driver;
using Pacus.Application.Interfaces;
using Pacus.Domain.Entities;
using Pacus.Domain.Enums;
using Pacus.Infrastructure.Mongo;

namespace Pacus.Infrastructure.Repositories;

public class UserRepository : IUserRepository
{
    private readonly MongoDbContext _context;

    public UserRepository(MongoDbContext context) => _context = context;

    public async Task<User?> GetByIdAsync(ObjectId id) =>
        await _context.Users.Find(u => u.Id == id).FirstOrDefaultAsync();

    public async Task<User?> GetByEmailAsync(string email) =>
        await _context.Users.Find(u => u.Email == email).FirstOrDefaultAsync();

    public async Task<User> CreateAsync(User user)
    {
        await _context.Users.InsertOneAsync(user);
        return user;
    }

    // Credential/account updates rotate the stamp atomically. A stale writer
    // must not restore credentials or a previously revoked session version.
    public async Task UpdateAsync(User user)
    {
        var previous = user.SessionVersion;
        user.SessionVersion = Guid.NewGuid().ToString("N");
        var result = await _context.Users.UpdateOneAsync(
            u => u.Id == user.Id && u.SessionVersion == previous,
            Builders<User>.Update
                .Set(u => u.PasswordHash, user.PasswordHash)
                .Set(u => u.PinHash, user.PinHash)
                .Set(u => u.RecoveryCodeHash, user.RecoveryCodeHash)
                .Set(u => u.SessionVersion, user.SessionVersion)
                .Set(u => u.UpdatedAt, DateTime.UtcNow));
        if (result.MatchedCount == 0)
        {
            user.SessionVersion = previous;
            throw new ConflictException("A conta mudou. Entre novamente e tente outra vez.");
        }
    }

    public Task RevokeSessionsAsync(ObjectId id) =>
        _context.Users.UpdateOneAsync(u => u.Id == id,
            Builders<User>.Update.Set(u => u.SessionVersion, Guid.NewGuid().ToString("N")));

    public Task<List<User>> GetByFamilyAndRoleAsync(ObjectId familyId, UserRole role) =>
        _context.Users.Find(u => u.FamilyId == familyId && u.Role == role).ToListAsync();

    public Task<List<User>> GetByFamilyCodeAsync(string familyCode) =>
        _context.Users.Find(u => u.FamilyCode == familyCode).ToListAsync();

    public Task<List<User>> GetByFamilyAsync(ObjectId familyId) =>
        _context.Users.Find(u => u.FamilyId == familyId).ToListAsync();

    public Task UpdateFamilyCodeForFamilyAsync(ObjectId familyId, string familyCode) =>
        _context.Users.UpdateManyAsync(
            u => u.FamilyId == familyId,
            Builders<User>.Update
                .Set(u => u.FamilyCode, familyCode)
                .Set(u => u.UpdatedAt, DateTime.UtcNow));

    public Task UpdateTimezoneForFamilyAsync(ObjectId familyId, string timezone) =>
        _context.Users.UpdateManyAsync(
            u => u.FamilyId == familyId,
            Builders<User>.Update
                .Set(u => u.Timezone, timezone)
                .Set(u => u.UpdatedAt, DateTime.UtcNow));

    public Task DeleteAllByFamilyAsync(ObjectId familyId) =>
        _context.Users.DeleteManyAsync(u => u.FamilyId == familyId);
}
