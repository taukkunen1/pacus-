using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Pacus.Application.DTOs;
using Pacus.Application.Interfaces;
using Pacus.Application.Services;
using Pacus.Api.Security;

namespace Pacus.Api.Controllers;

[ApiController]
[Route("api/v1/auth")]
[EnableRateLimiting("auth")]
public class AuthController : ControllerBase
{
    private readonly IAuthService _authService;

    private readonly BrowserSessionService _sessions;
    public AuthController(IAuthService authService, BrowserSessionService sessions)
    {
        _authService = authService;
        _sessions = sessions;
    }

    [Authorize]
    [HttpPost("logout")]
    public async Task<IActionResult> Logout()
    {
        if (!_sessions.IsAllowed(Request) || User.Identity?.AuthenticationType != BrowserSessionService.Scheme)
            return BadRequest(new { error = "Sessão de navegador inválida." });
        await _sessions.EndAsync(HttpContext);
        return NoContent();
    }

    [Authorize]
    [HttpGet("session")]
    public IActionResult Session() => Ok(new { status = "ok" });

    [Authorize]
    [HttpPost("revoke-sessions")]
    public async Task<IActionResult> RevokeSessions([FromServices] IUserRepository users,
        [FromServices] ICurrentUserService currentUser)
    {
        await users.RevokeSessionsAsync(currentUser.UserId);
        if (_sessions.IsAllowed(Request) && User.Identity?.AuthenticationType == BrowserSessionService.Scheme)
            await _sessions.EndAsync(HttpContext);
        return NoContent();
    }

    // Os try/catch abaixo continuam de proposito (ver Pacus.Api.Middleware.
    // AppExceptionHandler pro tratamento padrao do resto da API, achado #1 da
    // auditoria de API de 2026-09-01): aqui o UnauthorizedAccessException do
    // AuthService precisa virar 401 (nao autenticado -- credencial errada), nao o
    // 403 (autenticado mas sem permissao) que o handler global usa por padrao pro
    // resto dos controllers. Ambos os status sao "acesso negado" em ingles comum,
    // mas o significado HTTP e diferente, entao esta e a excecao a regra.
    [AllowAnonymous]
    [HttpPost("adult/login")]
    public async Task<IActionResult> AdultLogin([FromBody] AdultLoginRequest request)
    {
        try
        {
            if (_sessions.WantsCookie(Request) && !_sessions.IsAllowed(Request))
                return Unauthorized(new { error = "Origem de sessão inválida." });
            var result = await _authService.AdultLoginAsync(request.Email, request.Password);
            if (_sessions.WantsCookie(Request)) result = await _sessions.IssueAsync(HttpContext, result);
            return Ok(result);
        }
        catch (UnauthorizedAccessException ex)
        {
            return Unauthorized(new { error = ex.Message });
        }
    }

    [AllowAnonymous]
    [HttpPost("child/login")]
    public async Task<IActionResult> ChildLogin([FromBody] ChildLoginRequest request)
    {
        try
        {
            if (_sessions.WantsCookie(Request) && !_sessions.IsAllowed(Request))
                return Unauthorized(new { error = "Origem de sessão inválida." });
            var result = await _authService.ChildLoginAsync(request.UserId, request.Pin);
            if (_sessions.WantsCookie(Request)) result = await _sessions.IssueAsync(HttpContext, result);
            return Ok(result);
        }
        catch (UnauthorizedAccessException ex)
        {
            return Unauthorized(new { error = ex.Message });
        }
    }

    // "Esqueci minha senha" do adulto -- sem provedor de e-mail configurado neste projeto,
    // usa o recovery code mostrado uma unica vez no bootstrap (ver BootstrapService).
    [AllowAnonymous]
    [HttpPost("adult/reset-password")]
    public async Task<IActionResult> ResetAdultPassword([FromBody] ResetAdultPasswordRequest request)
    {
        // Mesma regra minima do cadastro (BootstrapService): senha nova com 8+ caracteres.
        if (string.IsNullOrEmpty(request.NewPassword) || request.NewPassword.Length < 8)
            return BadRequest(new { error = "A nova senha deve ter pelo menos 8 caracteres." });

        try
        {
            var newRecoveryCode = await _authService.ResetAdultPasswordAsync(
                request.Email, request.RecoveryCode, request.NewPassword);

            return Ok(new ResetAdultPasswordResponse(
                "Senha redefinida com sucesso. Guarde o novo codigo de recuperacao.",
                newRecoveryCode));
        }
        catch (UnauthorizedAccessException ex)
        {
            return Unauthorized(new { error = ex.Message });
        }
    }
}
