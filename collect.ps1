# Daily metrics collector for the Painted Origins dashboard (run by Task Scheduler at 09:00).
# Reads posted URLs from the posting log, asks Aside to read public counts, rewrites today's rows in data/metrics.csv, commits and pushes.
param([switch]$NoPush)
$repo = 'F:\painted-origins-stats'
$csv = "$repo\data\metrics.csv"
$runlog = "$repo\collect_log.txt"
$postlog = 'F:\Aside\unicorn_queue\post_log.txt'
$aside = 'C:\Users\RR\AppData\Local\Aside\CLI\current\aside.exe'
function Write-Run($m) { Add-Content -Encoding utf8 -Path $runlog -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $m) }
$today = Get-Date -Format 'yyyy-MM-dd'

# latest posted URL per platform/episode
$urls = @{}
foreach ($m in (Select-String -Path $postlog -Pattern '(youtube|tiktok|instagram) (ep\d+) : posted (https://[^\s''"\\]+)' -Encoding utf8)) {
  $g = $m.Matches[0].Groups
  $urls["$($g[1].Value)|$($g[2].Value)"] = $g[3].Value
}

$rules = 'READ ONLY. Do not like, follow, comment, pin, message, edit or delete anything. If a login screen or password prompt appears, type nothing: print STEP_FAILED=logged_out and stop. Give every number as a plain integer with no commas (convert 1.2K to 1200, 3.4M to 3400000). Use - when a number is not shown.'
$tasks = [ordered]@{
  youtube   = "YouTube Studio for channel 'Painted Origins' (@우하하-w6u). From the Content > Shorts list (and the video page if needed), read views, likes, comments for each video below. Read the channel's subscriber count from the Studio dashboard."
  tiktok    = "TikTok account @user4917629816259. For each video below, read views (from the profile grid) and likes, comments, shares (from the video page). Read the account's follower count from the profile."
  instagram = "instagram.com: switch to the account 0unicorrn0 with the account switcher (never log out). For each reel below read views (plays), likes, comments; shares only if shown. Read the follower count from the 0unicorrn0 profile. Finally switch the active account back to 0goosse0 and print IG_BACK=0goosse0."
}

$rows = @()
foreach ($pl in $tasks.Keys) {
  $list = $urls.Keys | Where-Object { $_ -like "$pl|*" } | Sort-Object | ForEach-Object { "$($_.Split('|')[1]) $($urls[$_])" }
  if (-not $list) { continue }
  $ask = "$rules`n$($tasks[$pl])`nVideos:`n$($list -join "`n")`nOutput one line per video exactly like ROW|ep11|views|likes|comments|shares and one line FOLLOWERS|number."
  $mutex = New-Object System.Threading.Mutex($false, 'Local\InstaQueuePost')
  try { $got = $mutex.WaitOne([TimeSpan]::FromMinutes(60)) } catch [System.Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) { Write-Run "$pl : skipped (Aside busy)"; continue }
  $out = & $aside exec --agent claude-code --title "Painted Origins stats $pl" --timeout 30m $ask 2>&1 | Out-String
  $mutex.ReleaseMutex()
  $n = 0
  foreach ($m in [regex]::Matches($out, 'ROW\|(ep\d+)\|([\d-]+)\|([\d-]+)\|([\d-]+)\|([\d-]+)')) {
    $ep = $m.Groups[1].Value
    if ($rows | Where-Object { $_.platform -eq $pl -and $_.ep -eq $ep }) { continue }
    $v = 2..5 | ForEach-Object { $x = $m.Groups[$_].Value; if ($x -eq '-') { '' } else { $x } }
    $rows += [pscustomobject]@{ date = $today; platform = $pl; ep = $ep; views = $v[0]; likes = $v[1]; comments = $v[2]; shares = $v[3]; followers = ''; url = $urls["$pl|$ep"] }
    $n++
  }
  $f = [regex]::Match($out, 'FOLLOWERS\|(\d+)')
  if ($f.Success) { $rows += [pscustomobject]@{ date = $today; platform = $pl; ep = 'ALL'; views = ''; likes = ''; comments = ''; shares = ''; followers = $f.Groups[1].Value; url = '' } }
  $fail = [regex]::Match($out, 'STEP_FAILED=\S+').Value
  $back = [regex]::Match($out, 'IG_BACK=\S+').Value
  Write-Run "$pl : $n videos, followers=$($f.Groups[1].Value) $fail $back"
}

if (-not $rows) { Write-Run 'no rows collected; nothing written'; exit 1 }
$head = 'date,platform,ep,views,likes,comments,shares,followers,url'
$keep = @()
if (Test-Path $csv) { $keep = Get-Content -Encoding utf8 $csv | Select-Object -Skip 1 | Where-Object { $_ -and -not $_.StartsWith("$today,") } }
$new = $rows | ForEach-Object { ($_.date, $_.platform, $_.ep, $_.views, $_.likes, $_.comments, $_.shares, $_.followers, $_.url) -join ',' }
[IO.File]::WriteAllLines($csv, [string[]](@($head) + $keep + $new), (New-Object System.Text.UTF8Encoding($false)))
Write-Run "wrote $($rows.Count) rows for $today"

if ($NoPush) { exit 0 }
Set-Location $repo
git add data/metrics.csv
git commit -q -m "data: metrics $today"
git push -q origin main
Write-Run "push exit=$LASTEXITCODE"
