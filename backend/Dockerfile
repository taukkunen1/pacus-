# ---- Build stage ----
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

# Copia só os csproj primeiro para aproveitar cache de "dotnet restore"
COPY src/Pacus.Domain/Pacus.Domain.csproj src/Pacus.Domain/
COPY src/Pacus.Application/Pacus.Application.csproj src/Pacus.Application/
COPY src/Pacus.Infrastructure/Pacus.Infrastructure.csproj src/Pacus.Infrastructure/
COPY src/Pacus.Api/Pacus.Api.csproj src/Pacus.Api/

RUN dotnet restore src/Pacus.Api/Pacus.Api.csproj

# Copia o resto do código e publica
COPY src/ src/
RUN dotnet publish src/Pacus.Api/Pacus.Api.csproj -c Release -o /app/publish --no-restore

# ---- Runtime stage ----
FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app/publish .

# Roda sem privilegios de root: se a API for comprometida, o atacante nao tem root no container.
RUN groupadd --system --gid 10001 pacus && useradd --system --uid 10001 --gid pacus --no-create-home pacus
USER pacus

# O Kestrel escuta em $PORT (8080 por padrao, sem exigir root).
ARG PACUS_RELEASE=unknown
ENV PACUS_RELEASE=$PACUS_RELEASE
ENV PORT=8080
EXPOSE 8080

ENTRYPOINT ["/bin/sh", "-c", "ASPNETCORE_URLS=http://+:${PORT} dotnet Pacus.Api.dll"]
