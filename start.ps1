param(
    [switch]$Log,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Extra
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$exe = Join-Path $PSScriptRoot '.venv\Scripts\codex-relay.exe'
$envFile = Join-Path $PSScriptRoot '.env'

if (!(Test-Path -LiteralPath $exe)) {
    throw "codex-relay не установлен: $exe`nВыполни: python -m venv .venv; .venv\Scripts\python.exe -m pip install codex-relay"
}
if (!(Test-Path -LiteralPath $envFile)) {
    throw "Нет файла .env — скопируй .env.example в .env и заполни."
}

foreach ($line in Get-Content -LiteralPath $envFile) {
    $t = $line.Trim()
    if (!$t -or $t.StartsWith('#')) { continue }
    $i = $t.IndexOf('=')
    if ($i -lt 1) { continue }
    $name = $t.Substring(0, $i).Trim()
    $value = $t.Substring($i + 1).Trim()
    if ($value.Length -ge 2 -and (($value[0] -eq '"' -and $value[-1] -eq '"') -or ($value[0] -eq "'" -and $value[-1] -eq "'"))) {
        $value = $value.Substring(1, $value.Length - 2)
    }
    Set-Item -Path "Env:$name" -Value $value
}

Write-Host "Апстрим: $env:CODEX_RELAY_UPSTREAM"
Write-Host "Слушает: http://$env:CODEX_RELAY_BIND`:$env:CODEX_RELAY_PORT"

if ($Log) {
    $logDir = Join-Path $PSScriptRoot 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $out = Join-Path $logDir "codex-relay_$stamp.log"
    Write-Host "Лог: $out  (ищи строку 'quirk fired')"
    & $exe @Extra 2>&1 | Tee-Object -FilePath $out
} else {
    & $exe @Extra
}
