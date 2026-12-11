# Run .\to-discord.ps1 and paste the webhook at the hidden prompt.
param([string]$Webhook, [switch]$ServerJournal, [string]$CacheDir = (Join-Path $env:USERPROFILE 'Zomboid'))
if ($ServerJournal -and -not $Webhook) { $Webhook = $env:KNOX_SCANNER_WEBHOOK }
$ErrorActionPreference = 'Stop'
if (-not $Webhook) {
    $secret = Read-Host 'Discord webhook URL' -AsSecureString
    $Webhook = [PSCredential]::new('webhook', $secret).GetNetworkCredential().Password
}
Add-Type -AssemblyName System.Net.Http
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [Net.Http.HttpClient]::new($handler)
function Send-Line([string]$line) {
    $backoff = 2
    do {
        $body = [Net.Http.StringContent]::new($line, [Text.Encoding]::UTF8, 'application/json')
        try {
            $response = $client.PostAsync($Webhook, $body).GetAwaiter().GetResult()
        } catch {
            if (-not $ServerJournal) { throw 'Connection failed. Delivery is unknown. Relay stopped.' }
            Write-Warning "Delivery pending. Retrying in $backoff seconds."
            Start-Sleep -Seconds $backoff
            $backoff = [Math]::Min(60, 2 * $backoff)
            $status = 503
            continue
        } finally {
            $body.Dispose()
        }
        try {
            $status = [int]$response.StatusCode
            if ($status -eq 429) {
                $delay = $response.Headers.RetryAfter.Delta
                if ($null -eq $delay) {
                    try {
                        $reply = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
                    } catch {
                        throw 'Discord returned an unreadable rate-limit response. Relay stopped.'
                    }
                    if ($null -eq $reply.retry_after -or [double]$reply.retry_after -lt 0) {
                        throw 'Discord rate-limited the relay without a retry interval. Relay stopped.'
                    }
                    $delay = [TimeSpan]::FromSeconds([double]$reply.retry_after)
                }
                Start-Sleep -Milliseconds ([Math]::Ceiling($delay.TotalMilliseconds))
            } elseif ($ServerJournal -and $status -ge 500 -and $status -lt 600) {
                Write-Warning "Discord returned HTTP $status. Retrying in $backoff seconds."
                Start-Sleep -Seconds $backoff
                $backoff = [Math]::Min(60, 2 * $backoff)
            } elseif (-not $response.IsSuccessStatusCode) {
                throw "Discord returned HTTP $status. Relay stopped."
            }
        } finally {
            $response.Dispose()
        }
    } while ($status -eq 429 -or ($ServerJournal -and $status -ge 500 -and $status -lt 600))
}

function Watch-ServerJournal {
    $feed = Join-Path $CacheDir 'Lua/KnoxScannerServer.txt'
    Write-Host "Watching $feed"
    while (-not [IO.File]::Exists($feed)) { Start-Sleep -Seconds 1 }
    $cursor = "$feed.cursor"
    $lock = [IO.File]::Open("$cursor.lock", 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $offset = if ([IO.File]::Exists($cursor)) { [long]([IO.File]::ReadAllText($cursor)) } else { 0 }
        while ($true) {
            if (-not [IO.File]::Exists($feed)) { Start-Sleep -Seconds 1; continue }
            $stream = [IO.File]::Open($feed, 'Open', 'Read', 'ReadWrite, Delete')
            try {
                if ($stream.Length -lt $offset) { $offset = 0 }
                $stream.Position = $offset
                $row = [IO.MemoryStream]::new()
                try {
                    while (($byte = $stream.ReadByte()) -ge 0) {
                        if ($byte -ne 10) { $row.WriteByte($byte); continue }
                        Send-Line ([Text.Encoding]::UTF8.GetString($row.ToArray()).TrimEnd([char]13))
                        $offset = $stream.Position
                        [IO.File]::WriteAllText("$cursor.tmp", [string]$offset)
                        if ([IO.File]::Exists($cursor)) {
                            $nullBackup = [System.Management.Automation.Language.NullString]::Value
                            [IO.File]::Replace("$cursor.tmp", $cursor, $nullBackup)
                        } else {
                            [IO.File]::Move("$cursor.tmp", $cursor)
                        }
                        $row.SetLength(0)
                    }
                } finally { $row.Dispose() }
            } finally { $stream.Dispose() }
            Start-Sleep -Seconds 1
        }
    } finally { $lock.Dispose() }
}

try {
    if ($ServerJournal) {
        try { $uri = [UriBuilder]::new($Webhook) } catch { throw 'Invalid webhook URL.' }
        if ($uri.Scheme -ne 'https' -and -not ($uri.Scheme -eq 'http' -and $uri.Uri.IsLoopback)) {
            throw 'Invalid webhook URL.'
        }
        $query = @($uri.Query.TrimStart('?').Split('&') | Where-Object { $_ -and $_ -notmatch '^wait=' })
        $uri.Query = ($query + 'wait=true') -join '&'
        $Webhook = $uri.Uri.AbsoluteUri
        Watch-ServerJournal
    } else {
        $feed = Join-Path $CacheDir 'Lua/KnoxScanner.txt'
        if (-not (Test-Path -LiteralPath $feed)) { New-Item -Path $feed -ItemType File | Out-Null }
        Get-Content -LiteralPath $feed -Encoding UTF8 -Wait -Tail 0 | ForEach-Object { Send-Line $_ }
    }
} finally {
    $client.Dispose()
}
