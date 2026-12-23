# Run from backend: powershell -NoProfile -File scripts/smoke-services.ps1
$ErrorActionPreference = 'Stop'
$container = 'chatnet-sovo-local-postgres-1'
$services = [ordered]@{ auth=18181; chat=18182; feed=18183; translate=18184; call=18185; gateway=18180 }
$local = Join-Path (Join-Path (Join-Path $PSScriptRoot '..') '.tmp') ("smoke-d-" + [Guid]::NewGuid().ToString("N"))
$remote = $null
$createdDB = $false
$started = @{}
$cleanupFailed = $false
$oldEnv = @{}
foreach ($name in @('GOOS','GOARCH','CGO_ENABLED','GOMAXPROCS')) { $oldEnv[$name] = [Environment]::GetEnvironmentVariable($name) }
function Assert-Exit($message) { if ($LASTEXITCODE -ne 0) { throw $message } }
function Stop-ServiceFixture($name) {
    if (!$started.ContainsKey($name)) { return }
    $fixturePid = (docker exec $container cat "$remote/$name.pid").Trim()
    Assert-Exit "cannot read owned $name pid"
    if ($fixturePid -notmatch '^\d+$') { throw "invalid $name pid" }
    $exe = docker exec $container readlink "/proc/$fixturePid/exe"
    if ($LASTEXITCODE -eq 0) {
        if ($exe -ne "$remote/$name") { throw "unowned $name process" }
        docker exec $container kill $fixturePid
        Assert-Exit "cannot stop owned $name fixture"
        for ($i=0; $i -lt 10; $i++) {
            Start-Sleep -Seconds 1
            docker exec $container test ! -e "/proc/$fixturePid/exe"
            if ($LASTEXITCODE -eq 0) { break }
        }
        Assert-Exit "$name fixture still running"
    }
    $null = $started.Remove($name)
}
function Assert-Ready($name) {
    $port = $services[$name]
    $result = docker exec $container wget -q -T 3 -O - "http://127.0.0.1:$port/ready"
    Assert-Exit "readiness failed: $name"
    if (($result | ConvertFrom-Json).status -ne 'ready') { throw "unexpected readiness: $name" }
    Write-Output ("READY_PASS=" + $name)
}
function Start-ServiceFixture($name) {
    $port = $services[$name]
    docker exec -d -e "DATABASE_URL=$dsn" -e "REDIS_URL=redis://chatnet-sovo-local-redis-1:6379/15" -e "PORT=$port" -e 'JWT_SECRET=smoke-fixture-only' -e 'GEMINI_API_KEY=' -e 'AI_API_KEY=' -e 'ONESIGNAL_APP_ID=' -e 'ONESIGNAL_REST_API_KEY=' -e 'S3_ENDPOINT=' -e 'S3_BUCKET=' -e 'S3_ACCESS_KEY_ID=' -e 'S3_SECRET_ACCESS_KEY=' -e 'RESEND_API_KEY=' -e 'LIVEKIT_API_KEY=' -e 'LIVEKIT_API_SECRET=' -e 'STATIC_DIR=' -e 'AUTH_URL=http://127.0.0.1:18181' -e 'CHAT_URL=http://127.0.0.1:18182' -e 'FEED_URL=http://127.0.0.1:18183' -e 'TRANSLATE_URL=http://127.0.0.1:18184' -e 'CALL_URL=http://127.0.0.1:18185' $container sh -c 'cd $1 || exit 1; echo $$ > $2.pid; exec ./$2 > $2.log 2>&1' sh $remote $name
    Assert-Exit "cannot start $name"
    $started[$name] = $true
    $path = if ($name -eq 'gateway') { 'api/health' } else { 'health' }
    for ($i=0; $i -lt 60; $i++) {
        $fixturePid = docker exec $container cat "$remote/$name.pid"
        $result = $null
        if ($LASTEXITCODE -eq 0 -and $fixturePid -match '^\d+$') {
            $exe = docker exec $container readlink "/proc/$fixturePid/exe"
            if ($LASTEXITCODE -eq 0 -and $exe -eq "$remote/$name") {
                $result = docker exec $container wget -q -T 2 -O - "http://127.0.0.1:$port/$path"
            }
        }
        if ($LASTEXITCODE -eq 0 -and $result) {
            $info = $result | ConvertFrom-Json
            $expected = if ($name -eq 'gateway') {'backend'} else {$name}
            if ($info.service -eq $expected) {
                if ($name -eq 'gateway' -and ($info.status -ne 'ok' -or @($info.components.PSObject.Properties | Where-Object { !$_.Value }).Count -gt 0)) {
                    throw 'gateway reports unhealthy component'
                }
                Write-Output ("HEALTH_PASS=" + $name)
                return
            }
        }
        Start-Sleep -Seconds 1
    }
    throw "health check failed: $name (inspect owned fixture log before cleanup if needed)"
}
Push-Location (Join-Path $PSScriptRoot '..')
try {
    New-Item -ItemType Directory -Path $local -Force | Out-Null
    $env:GOOS='linux'; $env:GOARCH='amd64'; $env:CGO_ENABLED='0'; $env:GOMAXPROCS='4'
    foreach($name in $services.Keys) {
        go build -o (Join-Path $local $name) "./cmd/$name"
        Assert-Exit "build failed: $name"
    }
    go test -c -o (Join-Path $local 'httpx-test') ./internal/httpx
    Assert-Exit 'readiness integration build failed'
    $user = (docker exec $container printenv POSTGRES_USER).Trim()
    Assert-Exit 'PostgreSQL container unavailable'
    if (!$user) { throw 'PostgreSQL user unavailable' }
    $dsn = "postgresql://$([Uri]::EscapeDataString($user))@/test_d?host=%2Fvar%2Frun%2Fpostgresql&sslmode=disable"
    docker exec $container createdb -U $user test_d
    Assert-Exit 'test_d is not newly created; refusing to use it'
    $createdDB = $true
    $remote = (docker exec $container mktemp -d /tmp/chatnet-smoke-d.XXXXXX).Trim()
    Assert-Exit 'cannot create fixture directory'
    if ($remote -notmatch '^/tmp/chatnet-smoke-d\.[A-Za-z0-9]+$') { throw 'unexpected fixture directory' }
    foreach ($name in $services.Keys) {
        docker cp (Join-Path $local $name) "${container}:$remote/$name"
        Assert-Exit "copy failed: $name"
        docker exec $container chmod 700 "$remote/$name"
        Assert-Exit "chmod failed: $name"
    }
    docker cp (Join-Path $local 'httpx-test') "${container}:$remote/httpx-test"
    Assert-Exit 'readiness test copy failed'
    docker exec $container chmod 700 "$remote/httpx-test"
    Assert-Exit 'readiness test chmod failed'
    Start-ServiceFixture 'auth'
    docker exec -e "TEST_DATABASE_URL=$dsn" -e 'TEST_REDIS_URL=redis://chatnet-sovo-local-redis-1:6379/15' $container "$remote/httpx-test" '-test.run=^TestReadyIntegration$' '-test.v' '-test.timeout=30s'
    Assert-Exit 'readiness integration failed'
    Stop-ServiceFixture 'auth'
    Start-ServiceFixture 'auth'
    Write-Output 'MIGRATIONS_TWICE=PASS'
    foreach ($name in @('chat','feed','translate','call','gateway')) { Start-ServiceFixture $name }
    foreach ($name in $services.Keys) { Assert-Ready $name }
    Write-Output 'SMOKE_SERVICES=6/6'
    Write-Output 'READY_SERVICES=6/6'
} finally {
    foreach ($name in @('gateway','call','translate','feed','chat','auth')) {
        try { Stop-ServiceFixture $name } catch { $cleanupFailed=$true; Write-Warning $_ }
    }
    if ($remote -and $remote -match '^/tmp/chatnet-smoke-d\.[A-Za-z0-9]+$' -and !$cleanupFailed) {
        foreach ($name in $services.Keys) {
            docker exec $container rm -f "$remote/$name" "$remote/$name.pid" "$remote/$name.log"
            if ($LASTEXITCODE -ne 0) { $cleanupFailed=$true }
        }
        docker exec $container rm -f "$remote/httpx-test"
        if ($LASTEXITCODE -ne 0) { $cleanupFailed=$true }
        docker exec $container rmdir $remote
        if ($LASTEXITCODE -ne 0) { $cleanupFailed=$true }
    }
    if ($createdDB) {
        docker exec $container dropdb -U $user test_d
        if ($LASTEXITCODE -ne 0) { $cleanupFailed=$true } else { Write-Output 'TEST_D_CLEANUP=0' }
    }
    if (Test-Path -LiteralPath $local) {
        foreach ($name in $services.Keys) {
            $file = Join-Path $local $name
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        }
        $testBinary=Join-Path $local 'httpx-test'
        if(Test-Path -LiteralPath $testBinary){Remove-Item -LiteralPath $testBinary}
        Remove-Item -LiteralPath $local
    }
    foreach ($name in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($name,$oldEnv[$name]) }
    Pop-Location
    if ($cleanupFailed) { throw 'fixture cleanup failed' }
}
