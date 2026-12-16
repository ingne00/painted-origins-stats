# 48-hour verdict for Painted Origins episodes: first collection taken 48h or more after the last platform post.
# Same thresholds as verdicts() in index.html. Output: data/verdict48.json
import csv, json, os, re
from datetime import datetime
D = os.path.dirname(os.path.abspath(__file__))
F = '%Y-%m-%d %H:%M'
log = open(r'F:\Aside\unicorn_queue\post_log.txt', encoding='utf-8-sig', errors='ignore').read()
posted = {}
for t, pl, ep in re.findall(r'\[(\d{4}-\d\d-\d\d \d\d:\d\d)\] (youtube|tiktok|instagram) (ep\d+) : posted', log):
    posted.setdefault(ep, {}).setdefault(pl, t)
# metrics.csv keeps the last run of each day
took = {}
for t, day in re.findall(r'\[(\d{4}-\d\d-\d\d \d\d:\d\d)\] wrote \d+ rows for (\S+)', open(D + r'\collect_log.txt', encoding='utf-8-sig').read()):
    took[day] = t
rows = {}
for r in csv.DictReader(open(D + r'\data\metrics.csv', encoding='utf-8-sig')):
    if r['channel'] == 'painted' and r['ep'] != 'ALL':
        rows.setdefault(r['ep'], {}).setdefault(r['date'], {})[r['platform']] = {k: int(r[k] or 0) for k in ('views', 'likes', 'comments')}
out = {}
for ep, p in sorted(posted.items()):
    last = datetime.strptime(max(p.values()), F)
    for day in sorted(rows.get(ep, {})):
        if day not in took:
            continue
        h = (datetime.strptime(took[day], F) - last).total_seconds() / 3600
        got = rows[ep][day]
        if h < 48 or len(got) < len(p):
            continue
        views = sum(x['views'] for x in got.values())
        rate = sum(x['likes'] + x['comments'] for x in got.values()) / views if views else 0
        verdict = '표본 적음' if views < 100 else '반응 좋음' if rate >= .03 else '훅·CTA 점검' if views >= 200 and rate < .015 else '보통'
        out[ep] = {'posted': max(p.values()), 'measured': took[day], 'hours': round(h), 'views': views,
                   'by': {k: v['views'] for k, v in got.items()}, 'rate': round(rate * 100, 2), 'verdict': verdict}
        break
json.dump(out, open(D + r'\data\verdict48.json', 'w', encoding='utf-8', newline='\n'), ensure_ascii=False, indent=1)
for e, v in out.items():
    print(e, v)
