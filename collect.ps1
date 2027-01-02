# Daily metrics collector for the Painted Origins + 몽글극장 + Toon Minute dashboard (run by Task Scheduler at 09:00).
# Reads posted URLs from the posting log, asks Aside to read public counts, saves today's rows to data/metrics.csv after each step, commits and pushes.
# -Only runs just the named steps: youtube tiktok instagram (Painted Origins), mongle, tmyoutube, tminstagram. Example: -Only youtube
param([switch]$NoPush, [string[]]$Only)
function Want($k) { -not $Only -or $Only -contains $k }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
$repo = 'G:\works\painted-origins-stats'
$csv = "$repo\data\metrics.csv"
$runlog = "$repo\collect_log.txt"
$postlog = 'G:\works\unicorn_queue\post_log.txt'
$aside = "$env:LOCALAPPDATA\Aside\CLI\current\aside.exe"
function Write-Run($m) { Add-Content -Encoding utf8 -Path $runlog -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $m) }
$today = Get-Date -Format 'yyyy-MM-dd'

# latest posted URL per platform/episode
$urls = @{}
foreach ($m in (Select-String -Path $postlog -Pattern '(youtube|tiktok|instagram) (ep\d+) : posted (https://[^\s''"\\]+)' -Encoding utf8)) {
  $g = $m.Matches[0].Groups
  $urls["$($g[1].Value)|$($g[2].Value)"] = $g[3].Value
}

$rules = 'READ ONLY. Do not like, follow, comment, pin, message, edit or delete anything. If a login screen or password prompt appears, type nothing: print STEP_FAILED=<reason> with the reason logged_out, and stop. Give every number as a plain integer with no commas (convert 1.2K to 1200, 3.4M to 3400000). Use - when a number is not shown.'
$tasks = [ordered]@{
  youtube   = "YouTube Studio for channel 'Painted Origins' (@우하하-w6u). From the Content > Shorts list (and the video page if needed), read views, likes, comments for each video below. Read the channel's subscriber count from the Studio dashboard."
  tiktok    = "TikTok account @user4917629816259. For each video below, read views, likes, comments, shares. Views: use the play count on the profile grid; if the grid shows no number, open TikTok Studio (tiktok.com/tiktokstudio/content) and read the views there, or read the play count on the video page. Never give - for views when any of these shows it. Read the account's follower count from the profile."
  instagram = "instagram.com: switch to the account 0unicorrn0 with the account switcher (never log out). For each reel below read views (plays), likes, comments; shares only if shown. Read the follower count from the 0unicorrn0 profile. Finally switch the active account back to 0goosse0 and print IG_BACK=0goosse0."
}

$rows = @()
$head = 'date,channel,platform,ep,title,views,likes,comments,shares,followers,url'
# Saves after every step, so a killed run keeps what it already read. Replaces only today's rows of that channel+platform.
function Save-Step($ch, $pl) {
  $new = @($script:rows | Where-Object { $_.channel -eq $ch -and $_.platform -eq $pl } | ForEach-Object { ($_.date, $_.channel, $_.platform, $_.ep, $_.title, $_.views, $_.likes, $_.comments, $_.shares, $_.followers, $_.url) -join ',' })
  if (-not $new) { return }
  $keep = @()
  if (Test-Path $csv) { $keep = @(Get-Content -Encoding utf8 $csv | Select-Object -Skip 1 | Where-Object { $_ -and -not $_.StartsWith("$today,$ch,$pl,") }) }
  [IO.File]::WriteAllLines($csv, [string[]](@($head) + $keep + $new), (New-Object System.Text.UTF8Encoding($false)))
}
function Add-Rows($out, $ch, $pl, $idPat, $urlOf) {
  $n = 0
  $out = $out -replace '\s*ROW\|', "
ROW|"
  foreach ($m in [regex]::Matches($out, "ROW\|($idPat)\|([\d-]+)\|([\d-]+)\|([\d-]+)\|([\d-]+)(?:\|([^\r\n]*))?")) {
    $ep = $m.Groups[1].Value
    if ($script:rows | Where-Object { $_.channel -eq $ch -and $_.platform -eq $pl -and $_.ep -eq $ep }) { continue }
    $v = 2..5 | ForEach-Object { $x = $m.Groups[$_].Value; if ($x -eq '-') { '' } else { $x } }
    $title = ($m.Groups[6].Value -replace '[,|"]', ' ' -replace '\s{2,}', ' ').Trim()
    $script:rows += [pscustomobject]@{ date = $today; channel = $ch; platform = $pl; ep = $ep; title = $title; views = $v[0]; likes = $v[1]; comments = $v[2]; shares = $v[3]; followers = ''; url = (& $urlOf $ep) }
    $n++
  }
  $f = [regex]::Match($out, 'FOLLOWERS\|(\d+)')
  if ($f.Success) { $script:rows += [pscustomobject]@{ date = $today; channel = $ch; platform = $pl; ep = 'ALL'; title = ''; views = ''; likes = ''; comments = ''; shares = ''; followers = $f.Groups[1].Value; url = '' } }
  $flags = ([regex]::Matches($out, '(?m)^[\s>*`-]*(STEP_FAILED|IG_BACK|YT_BACK)=(?!<)[^\s)]+') | ForEach-Object { $_.Value -replace '^[\s>*`-]+', '' } | Where-Object { $_ } | Select-Object -Unique) -join ' '
  Write-Run "$ch $pl : $n videos, followers=$($f.Groups[1].Value) $flags"
  Save-Step $ch $pl
}
function Invoke-Aside($title, $ask) {
  $mutex = New-Object System.Threading.Mutex($false, 'Local\InstaQueuePost')
  try { $got = $mutex.WaitOne([TimeSpan]::FromMinutes(120)) } catch [System.Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) { Write-Run "$title : skipped (Aside busy)"; return '' }
  $out = & $aside exec --agent claude-code --title $title --timeout 30m $ask 2>&1 | Out-String
  $mutex.ReleaseMutex()
  return $out
}
foreach ($pl in $tasks.Keys) {
  $list = $urls.Keys | Where-Object { $_ -like "$pl|*" } | Sort-Object | ForEach-Object { "$($_.Split('|')[1]) $($urls[$_])" }
  if (-not $list -or -not (Want $pl)) { continue }
  $ask = "$rules`n$($tasks[$pl])`nVideos:`n$($list -join "`n")`nOutput one line per video exactly like ROW|ep11|views|likes|comments|shares and one line FOLLOWERS|number."
  $out = Invoke-Aside "Painted Origins stats $pl" $ask
  $p = $pl
  Add-Rows $out 'painted' $pl 'ep\d+' { param($e) $urls["$p|$e"] }.GetNewClosure()
}

# 몽글극장 (YouTube only, made-for-kids brand channel under the 니그스 Google account)
$mongle = "$rules`nYouTube Studio: note which channel is active now. Open the account switcher and switch to the brand channel '몽글극장' (@mongletheater, id UCIve71nRLvjQhLeg9MSttDA). In Content, read EVERY video on BOTH tabs: first the Videos tab (동영상, holds the 14+ '[한글 공부]' long videos and the 동화/동요 videos; it is paginated, so go through every page), then the Shorts tab. For each: video id, views, likes, comments, and the title. The channel has at least 23 videos; if you have fewer rows than that, you skipped a tab or a page: go back and finish before printing. Read the subscriber count from the dashboard. Then switch back to the channel that was active at the start and print YT_BACK=<that channel name>.`nOutput one line per video exactly like ROW|<videoId>|views|likes|comments|-|<title> and one line FOLLOWERS|number."
if (Want 'mongle') {
$out = Invoke-Aside '몽글극장 stats youtube' $mongle
Add-Rows $out 'mongle' 'youtube' '[A-Za-z0-9_-]{11}' { param($e) "https://youtu.be/$e" }
}

# Toon Minute (English animation channel, not for kids; YouTube brand channel + Instagram 0deerr0)
$tmyt = "$rules`nYouTube Studio: note which channel is active now. Open the account switcher and switch to the brand channel 'Toon Minute' (@toonminuteshorts, id UCulnkZFCjIGfVPDHJvOevJw). In Content, read EVERY video (Videos tab and Shorts tab): video id, views, likes, comments, and the title. Read the subscriber count from the dashboard. Then switch back to the channel that was active at the start and print YT_BACK=<that channel name>.`nOutput one line per video exactly like ROW|<videoId>|views|likes|comments|-|<title> and one line FOLLOWERS|number."
if (Want 'tmyoutube') {
$out = Invoke-Aside 'Toon Minute stats youtube' $tmyt
Add-Rows $out 'toonminute' 'youtube' '[A-Za-z0-9_-]{11}' { param($e) "https://youtu.be/$e" }
}
$tmig = "$rules`ninstagram.com: switch to the account 0deerr0 with the account switcher (never log out). Open every reel on the 0deerr0 profile: read the reel code from its URL (instagram.com/reel/<code>/), views (plays), likes, comments, shares only if shown, and the first line of the caption. Then open https://www.instagram.com/0deerr0/ directly and read the follower count from the profile header: it is the number next to the word followers (or follower when it is 1), NOT posts and NOT following; a small account can have 1 or 2. Print it as FOLLOWERS|<that number> and also FOLLOWERS_TEXT|<the header text exactly as shown, e.g. 3 posts 1 follower 5 following>. Finally switch the active account back to 0goosse0 and print IG_BACK=0goosse0.`nOutput one line per reel exactly like ROW|<code>|views|likes|comments|shares|<caption first line> and one line FOLLOWERS|number."
if (Want 'tminstagram') {
$out = Invoke-Aside 'Toon Minute stats instagram' $tmig
Add-Rows $out 'toonminute' 'instagram' '[A-Za-z0-9_-]{9,14}' { param($e) "https://www.instagram.com/reel/$e/" }
}

if (-not $rows) { Write-Run 'no rows collected; nothing written'; exit 1 }
Write-Run "wrote $($rows.Count) rows for $today"

if ($NoPush) { exit 0 }
Set-Location $repo
python -X utf8 verdict48.py
git add data/metrics.csv data/verdict48.json
git commit -q -m "data: metrics $today"
git push -q origin main
Write-Run "push exit=$LASTEXITCODE"
