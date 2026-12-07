param(
    [string]$Out = "$PSScriptRoot\..\logs\sao-mem.log",
    [int]$Minutes = 25,
    [int]$IntervalSeconds = 15,
    [string]$Process = "SAO Utils"
)
# Logs "HH:mm:ss PID private-MB" for the process every few seconds (survives restarts: looks it up each time).
$end = (Get-Date).AddMinutes($Minutes)
while ((Get-Date) -lt $end) {
    $p = Get-Process $Process -ErrorAction SilentlyContinue | Select-Object -First 1
    $line = (Get-Date -Format HH:mm:ss) + " " + $(if ($p) { "{0} {1:N1}" -f $p.Id, ($p.PrivateMemorySize64 / 1MB) } else { "-" })
    Add-Content -Path $Out -Value $line
    [Threading.Thread]::Sleep($IntervalSeconds * 1000)
}
