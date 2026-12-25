Set-Location $PSScriptRoot

$previous = $env:LUA_INIT
$failed = 0
try {
  # Test this checkout's sources rather than the installed package.
  $env:LUA_INIT = '@tests/support/use_sources.lua'
  foreach ($f in Get-ChildItem tests\test_*.lua) {
    Write-Host "=== $($f.Name) ==="
    & .\lua.bat $f.FullName
    if ($LASTEXITCODE -ne 0) { $failed++ }
  }
} finally {
  $env:LUA_INIT = $previous
}
if ($failed -gt 0) {
  Write-Host "`n$failed test file(s) FAILED" -ForegroundColor Red
  exit 1
} else {
  Write-Host "`nAll test files passed" -ForegroundColor Green
}
