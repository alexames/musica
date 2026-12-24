Set-Location $PSScriptRoot

# The generation tests need z3. Use the sibling lua-z3 checkout: rock\z3.lua
# loads z3_native.dll and libz3.dll from its Lua 5.4 distribution.
$luaZ3 = Join-Path $PSScriptRoot '..\lua-z3'
$hasZ3 = Test-Path "$luaZ3\dist\lua54\z3_native.dll"
$needsZ3 = 'test_generator.lua', 'test_rules.lua'

$previous = $env:LUA_INIT, $env:LUA_PATH, $env:LUA_CPATH, $env:PATH
$failed = 0
try {
  # Test this checkout's sources rather than the installed package.
  $env:LUA_INIT = '@tests/support/use_sources.lua'
  if ($hasZ3) {
    $env:PATH = "$luaZ3\dist\lua54;$env:PATH"
    $env:LUA_PATH = "$luaZ3\rock\?.lua;$env:LUA_PATH;;"
    $env:LUA_CPATH = "$luaZ3\dist\lua54\?.dll;$env:LUA_CPATH;;"
  }
  foreach ($f in Get-ChildItem tests\test_*.lua) {
    if (-not $hasZ3 -and $needsZ3 -contains $f.Name) {
      Write-Host "=== $($f.Name) === SKIPPED: no lua-z3" -ForegroundColor Yellow
      continue
    }
    Write-Host "=== $($f.Name) ==="
    & .\lua.bat $f.FullName
    if ($LASTEXITCODE -ne 0) { $failed++ }
  }
} finally {
  $env:LUA_INIT, $env:LUA_PATH, $env:LUA_CPATH, $env:PATH = $previous
}
if ($failed -gt 0) {
  Write-Host "`n$failed test file(s) FAILED" -ForegroundColor Red
  exit 1
} else {
  Write-Host "`nAll test files passed" -ForegroundColor Green
}
