# Painted Origins 성과 대시보드

Painted Origins 쇼츠의 YouTube·TikTok·Instagram 공개 수치를 하루 한 번 모아서 보여 주는 대시보드입니다.

- 대시보드: `index.html` (GitHub Pages)
- 데이터: `data/metrics.csv` — `date,platform,ep,views,likes,comments,shares,followers,url`
  - `ep=ALL` 행은 계정 팔로워·구독자 수입니다.
  - 비어 있는 칸은 그날 화면에서 수치를 읽지 못한 것입니다.
- 수집: `collect.ps1`가 Windows 작업 스케줄러로 매일 09:00에 실행됩니다(PC가 꺼져 있었으면 켜진 뒤 실행). 같은 날 다시 실행하면 그날 행만 바뀝니다.
