<#
.SYNOPSIS
  GitHub 릴리스 게시 (윈도우 PowerShell 5.1 · 7) — scripts/publish_release.sh 와 같은 일.

.DESCRIPTION
  선행 조건: src 에서 build_release.py 를 실행해 src\release\CoreDotPrinter-<판>.exe 가 있다.
  - 새 판: gh release create <판> <파일> --latest --title … --notes-file <CHANGELOG.md 의 '## v<판>' 절>.
    그 판의 릴리스가 이미 있으면 멈춘다 (-Patch 가 아니면).
  - -Patch: 같은 판에 파일만 바꿔 올린다 (gh release upload --clobber) 그리고 릴리스 본문 끝에
    '수정판 <YYYY-MM-DD HH:MM> (빌드 <BUILD>, 소스 <짧은 sha>): <-Notes>' 한 줄을 붙인다. 판 번호를 올리지 않는 작은 고침
    (1.0.0 부터). GitHub 의 파일이 이미 이 파일과 같으면 '이미 같은 파일입니다' 로 멈춘다.
  - 끝나면 GitHub 의 확인 값(digest)이 이 파일의 SHA-256 과 같은지, releases/latest 가 이 판인지 본다 —
    키오스크 PC 의 코어닷 관리센터는 그 둘로 새 파일을 알아본다.
  이 스크립트는 git 을 푸시하지 않는다. 바깥 저장소 · src 의 main 이 origin/main 과 같지 않으면, src 에 커밋하지 않은
  변경이 있거나 exe 가 src 의 마지막 커밋보다 오래됐거나 만든 때 파일(.build.txt)이 없으면 멈춘다 (-DryRun 은 알리기만).
  새 태그는 --target 으로 바깥 저장소의 HEAD 커밋에 단다.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1 -DryRun
  powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1
  powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1 -Patch -Notes "용지 걸림 알림 고침"
#>
[CmdletBinding()]
param(
    [switch]$Patch,
    [string]$Notes = "",
    [switch]$DryRun
)
$ErrorActionPreference = "Stop"
# gh 의 출력(UTF-8)을 한글 그대로 읽게 — 윈도우 PowerShell 5.1 은 기본이 CP949
# 그래도 한글이 든 것(릴리스 본문)은 stdout 으로 되읽지 않고 파일로 받는다 (Read-GhToFile) · 쓸 때는 --notes-file
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$Repo = "CoreDotToday/coredot-printer-v2"
$Title = "프린터 서버"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Fail([string]$msg) { Write-Host "[ERROR] $msg" -ForegroundColor Red; exit 1 }

# gh 의 출력을 콘솔 코드 페이지를 거치지 않고 파일(바이트 그대로)로 받아 UTF-8 로 읽는다
# 릴리스의 파일 하나의 digest — jq 안에 큰따옴표를 넣으면 PowerShell 5.1 이 지워 버려 JSON 을 받아 여기서 고른다
function Get-AssetDigest([string]$tag, [string]$assetName) {
    $json = (& $gh api "repos/$Repo/releases/tags/$tag" --jq .assets) -join ""
    if (-not $json) { return "" }
    $hit = @($json | ConvertFrom-Json) | Where-Object { $_.name -eq $assetName } | Select-Object -First 1
    if ($hit -and $hit.digest) { return [string]$hit.digest } else { return "" }
}

function Read-GhToFile([string[]]$ghArgs) {
    $out = [System.IO.Path]::GetTempFileName()
    try {
        $p = Start-Process -FilePath $gh -ArgumentList $ghArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput $out
        if ($p.ExitCode -ne 0) { return $null }
        return [System.IO.File]::ReadAllText($out, [Text.UTF8Encoding]::new($false))
    } finally { Remove-Item $out -ErrorAction SilentlyContinue }
}

# gh — PATH 에 없으면 기본 설치 자리
$gh = (Get-Command gh -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $gh) {
    foreach ($p in @("$env:ProgramFiles\GitHub CLI\gh.exe", "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")) {
        if ($p -and (Test-Path $p)) { $gh = $p; break }
    }
}
if (-not $gh) { Fail "gh(GitHub CLI)를 찾지 못했습니다 — https://cli.github.com 에서 설치하고 'gh auth login' 하세요." }

# 판은 src\app\__init__.py 의 VERSION 하나
$init = Get-Content -Raw -Encoding UTF8 "src\app\__init__.py"
if ($init -notmatch '(?m)^VERSION = "([^"]+)"') { Fail "src\app\__init__.py 에서 VERSION 을 찾지 못했습니다." }
$Version = $Matches[1]
$Tag = $Version
$Asset = Join-Path $root "src\release\CoreDotPrinter-$Tag.exe"
Write-Host "판: $Version → 태그: $Tag$(if ($Patch) { ' (같은 판 수정판)' })"
if (-not (Test-Path $Asset)) { Fail "파일이 없습니다: $Asset`n        src 에서 'build_venv\Scripts\python build_release.py' 를 먼저 하세요." }
$sha = (Get-FileHash -Algorithm SHA256 $Asset).Hash.ToLower()
$size = (Get-Item $Asset).Length
Write-Host "파일: $Asset ($size 바이트, SHA-256 $sha)"

# 만든 때 — build_release.py 가 exe 옆에 적어 둔 것 (exe 안의 BUILD 와 같다). 없으면 파일 시각
$stampFile = [System.IO.Path]::ChangeExtension($Asset, ".build.txt")
$Build = ""
if (Test-Path $stampFile) { $Build = (Get-Content -Raw -Encoding UTF8 $stampFile).Trim() }

# 있나 — 없으면 gh 가 stderr 에 쓴다 (5.1 은 그것을 오류로 던지므로 잠시 Continue)
$ErrorActionPreference = "Continue"
& $gh release view $Tag --repo $Repo 2>&1 | Out-Null
$exists = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = "Stop"

Write-Host "[알림] 이 스크립트는 git 을 푸시하지 않습니다 — main 을 먼저 푸시해 두세요 (릴리스가 그 커밋을 가리킵니다)." -ForegroundColor Yellow

# 내기 전 점검 — 틀리면 멈춘다 (-DryRun 이면 알리기만)
$problems = New-Object System.Collections.Generic.List[string]
function Invoke-Git([string]$dir, [string[]]$gitArgs) {
    $ErrorActionPreference = "Continue"   # git 이 stderr 에 쓰면 5.1 이 오류로 던지지 않게
    $out = & git -C $dir @gitArgs 2>$null
    return @{ Code = $LASTEXITCODE; Text = (($out | ForEach-Object { "$_" }) -join "`n").Trim() }
}
$srcDir = Join-Path $root "src"
if (-not $Build) { $problems.Add("만든 때 파일이 없습니다: $stampFile — build_release.py 로 다시 빌드하세요") }
$dirty = Invoke-Git $srcDir @("status", "--porcelain")
if ($dirty.Code -ne 0) { $problems.Add("src 의 git 상태를 읽지 못했습니다") }
elseif ($dirty.Text) { $problems.Add("src 에 커밋하지 않은 변경이 있습니다 — 커밋한 소스로 빌드해야 합니다:`n$($dirty.Text)") }
$srcTime = Invoke-Git $srcDir @("log", "-1", "--format=%ct")
if ($srcTime.Code -eq 0 -and $srcTime.Text) {
    $headUtc = [DateTimeOffset]::FromUnixTimeSeconds([long]$srcTime.Text).UtcDateTime
    if ((Get-Item $Asset).LastWriteTimeUtc -lt $headUtc) {
        $problems.Add("exe 가 src 의 마지막 커밋($($headUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm')))보다 오래됐습니다 — 다시 빌드하세요")
    }
}
$OuterHead = ""
foreach ($d in @(@{ Name = "바깥 저장소"; Dir = $root }, @{ Name = "src"; Dir = $srcDir })) {
    $f = Invoke-Git $d.Dir @("fetch", "origin", "main", "--quiet")
    $head = Invoke-Git $d.Dir @("rev-parse", "HEAD")
    $remote = Invoke-Git $d.Dir @("rev-parse", "origin/main")
    if ($d.Dir -eq $root) { $OuterHead = $head.Text }
    if ($f.Code -ne 0) { $problems.Add("$($d.Name): origin main 을 가져오지 못했습니다") }
    elseif ($head.Text -ne $remote.Text) { $problems.Add("$($d.Name): HEAD($($head.Text.Substring(0, [Math]::Min(7, $head.Text.Length))))가 origin/main 과 다릅니다 — main 을 먼저 푸시하세요") }
}
if ($problems.Count) {
    foreach ($p in $problems) { Write-Host "[$(if ($DryRun) { 'WARN' } else { 'ERROR' })] $p" -ForegroundColor $(if ($DryRun) { 'Yellow' } else { 'Red' }) }
    if (-not $DryRun) { exit 1 }
}

if ($Patch) {
    if (-not $exists) { Fail "릴리스 $Tag 가 없습니다 — -Patch 는 이미 낸 판에 파일만 바꿉니다. 새 판은 -Patch 없이." }
    if (-not $Notes.Trim()) { Fail "-Notes '무엇을 고쳤는지' 를 적으세요." }
    # 이미 같은 파일이면 올리지 않는다
    $name0 = Split-Path -Leaf $Asset
    $current = (Get-AssetDigest $Tag $name0).Trim()
    if ($current -eq "sha256:$sha") { Fail "이미 같은 파일입니다 — GitHub 의 $name0 가 이 파일과 같습니다 (다시 빌드했는지 보세요)." }
    # 소스 커밋 (비공개 src 저장소의 짧은 sha)
    $src = ((& git -C (Join-Path $root "src") rev-parse --short HEAD) -join "").Trim()
    if (-not $src) { $src = "?" }
    $line = "수정판 $(Get-Date -Format 'yyyy-MM-dd HH:mm') (빌드 $Build, 소스 $src): $($Notes.Trim())"
    $body = Read-GhToFile @("release", "view", $Tag, "--repo", $Repo, "--json", "body", "--jq", ".body")
    if ($null -eq $body) { Fail "릴리스 본문을 읽지 못했습니다." }
    $newBody = ($body.TrimEnd()) + "`n`n- $line`n"
    if ($DryRun) {
        Write-Host "[DRY-RUN] gh release upload $Tag `"$Asset`" --clobber"
        Write-Host "[DRY-RUN] 지금 본문의 끝 3줄:"
        ($body.TrimEnd() -split "`n") | Select-Object -Last 3 | ForEach-Object { Write-Host "    $_" }
        Write-Host "[DRY-RUN] 본문 끝에: - $line"
        Write-Host "[DRY-RUN] gh release edit $Tag --latest"
        exit 0
    }
    & $gh release upload $Tag $Asset --repo $Repo --clobber
    if ($LASTEXITCODE -ne 0) { Fail "파일을 올리지 못했습니다." }
    $tmp = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $newBody, (New-Object System.Text.UTF8Encoding($false)))
        & $gh release edit $Tag --repo $Repo --notes-file $tmp --latest
        if ($LASTEXITCODE -ne 0) { Fail "릴리스 본문을 고치지 못했습니다." }
    } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
} else {
    if ($exists) {
        if ($DryRun) { Write-Host "[WARN] 릴리스 $Tag 가 이미 있습니다 (dry-run 이라 계속)." -ForegroundColor Yellow }
        else { Fail "릴리스 $Tag 가 이미 있습니다.`n        같은 판의 수정판이면 -Patch -Notes '…', 새 판이면 src\app\__init__.py 의 VERSION 을 먼저 올리세요." }
    }
    # CHANGELOG.md 의 '## v<판>' 절을 릴리스 노트로
    $lines = Get-Content -Encoding UTF8 "CHANGELOG.md"
    $out = New-Object System.Collections.Generic.List[string]
    $found = $false
    foreach ($l in $lines) {
        if ($l.StartsWith("## v$Version")) { $found = $true }
        elseif ($found -and $l.StartsWith("## ")) { break }
        if ($found) { $out.Add($l) }
    }
    if (-not $found -or $out.Count -lt 2) { Fail "CHANGELOG.md 에서 '## v$Version' 절을 찾지 못했습니다. 변경 내역을 먼저 쓰세요." }
    $notesText = ($out -join "`n") + "`n"
    Write-Host "--- 릴리스 노트 (CHANGELOG.md v$Version 절) ---"
    Write-Host $notesText
    Write-Host "----------------------------------------------"
    if ($DryRun) {
        Write-Host "[DRY-RUN] gh release create $Tag `"$Asset`" --target $OuterHead --latest --title `"$Title`" --notes-file <노트>"
        exit 0
    }
    $tmp = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $notesText, (New-Object System.Text.UTF8Encoding($false)))
        & $gh release create $Tag $Asset --repo $Repo --target $OuterHead --latest --title $Title --notes-file $tmp
        if ($LASTEXITCODE -ne 0) { Fail "릴리스를 만들지 못했습니다." }
    } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
}

# 확인 — GitHub 의 digest 가 이 파일과 같은가, latest 가 이 판인가 (digest 는 올린 직후 잠깐 비어 있을 수 있다)
$name = Split-Path -Leaf $Asset
$digest = ""
for ($i = 0; $i -lt 10 -and -not $digest; $i++) {
    if ($i) { Start-Sleep -Seconds 3 }
    $digest = Get-AssetDigest $Tag $name
}
$latest = (& $gh api "repos/$Repo/releases/latest" --jq .tag_name) -join ""
$ok = $true
if ($digest -ne "sha256:$sha") { Write-Host "[ERROR] GitHub 의 확인 값 '$digest' ≠ 이 파일 sha256:$sha" -ForegroundColor Red; $ok = $false }
else { Write-Host "[OK] GitHub 의 확인 값 = 이 파일의 SHA-256" }
if ($latest -ne $Tag) { Write-Host "[ERROR] releases/latest 가 '$latest' 입니다 (기대 $Tag)" -ForegroundColor Red; $ok = $false }
else { Write-Host "[OK] releases/latest = $Tag" }
if (-not $ok) { exit 1 }
Write-Host "[SUCCESS] 릴리스 $Tag $(if ($Patch) { '수정판 ' })게시 완료 (빌드 $Build)" -ForegroundColor Green
