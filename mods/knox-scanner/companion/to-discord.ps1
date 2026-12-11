# Run .\to-discord.ps1 and paste the webhook at the hidden prompt.
param([string]$Webhook)
$ErrorActionPreference = 'Stop'
if (-not $Webhook) {
    $secret = Read-Host 'Discord webhook URL' -AsSecureString
    $Webhook = [PSCredential]::new('webhook', $secret).GetNetworkCredential().Password
}
$feed = Join-Path $env:USERPROFILE 'Zomboid/Lua/KnoxScanner.txt'
if (-not (Test-Path -LiteralPath $feed)) { New-Item -Path $feed -ItemType File | Out-Null }

Add-Type -AssemblyName System.Net.Http
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [Net.Http.HttpClient]::new($handler)
try {
    Get-Content -LiteralPath $feed -Encoding UTF8 -Wait -Tail 0 | ForEach-Object {
        $line = $_
        do {
            $body = [Net.Http.StringContent]::new($line, [Text.Encoding]::UTF8, 'application/json')
            try {
                $response = $client.PostAsync($Webhook, $body).GetAwaiter().GetResult()
            } catch {
                throw 'Connection failed. Delivery is unknown. Relay stopped.'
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
                } elseif (-not $response.IsSuccessStatusCode) {
                    throw "Discord returned HTTP $status. Relay stopped."
                }
            } finally {
                $response.Dispose()
            }
        } while ($status -eq 429)
    }
} finally {
    $client.Dispose()
}
