# 코어닷투데이 AI 키오스크 프린터 서버

로컬 프린터를 HTTP API로 제어하는 서버입니다.

## 다운로드

[Releases](https://github.com/CoreDotToday/coredot-printer-v2/releases)에서 `CoreDotPrinter-<버전>.exe` 다운로드

## 사용법

1. `CoreDotPrinter-<버전>.exe` 실행
2. 프린터 선택
3. **시작** 클릭
4. `http://localhost:8000`에서 API 사용

## API

| 엔드포인트 | 설명 |
|-----------|------|
| `GET /health` | 상태·버전 확인 |
| `GET /printers` | 프린터 목록 |
| `POST /print-image` | 이미지 인쇄 (`job_id` 반환) |
| `GET /print-jobs/{job_id}` | 인쇄 작업 상태 |
| `POST /close-kiosk`, `POST /shutdown` | 키오스크·시스템 제어 (기본: 같은 PC만) |
| `GET /docs` | API 문서 |

자세한 사용법·설정·문제 해결은 [help.md](help.md) 참고.

### 인쇄 예시

```bash
curl -X POST -F "file=@image.png" http://localhost:8000/print-image
```

## 개발용 모의 서버 (맥/리눅스)

실서버는 Windows 전용입니다. 맥·리눅스에서 키오스크 앱을 개발할 때는 모의 서버를 사용하세요 (Python 3.9+만 필요):

```bash
curl -O https://raw.githubusercontent.com/CoreDotToday/coredot-printer-v2/main/dev/printer_mock.py
python3 printer_mock.py
```

동일한 API를 제공하며, 인쇄된 이미지는 `./mock-prints/`에 저장되고 자동으로 미리보기가 열립니다.
`Mock Printer Offline` 프린터로 인쇄하면 실패(job `error`) 케이스를 재현할 수 있습니다.
옵션: `--port`, `--delay <초>`, `--no-preview`

## 요구사항

- Windows 10/11
- 프린터 드라이버 설치

## 릴리스 (윈도우)

```powershell
# src 에서 — 빌드 (만든 때가 exe 에 들어감: v1.0.0 · 12-18 14:30)
cd src; build_venv\Scripts\python build_release.py; cd ..
# 새 판 — CHANGELOG.md 의 '## v<판>' 절이 릴리스 노트, 늘 latest
powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1
# 같은 판의 작은 고침 — 같은 태그에 파일만 바꾸고 본문에 '수정판 …' 한 줄, GitHub 확인 값 · latest 를 확인
powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1 -Patch -Notes "무엇을 고쳤는지"
```

스크립트는 git 을 푸시하지 않습니다 — main 을 먼저 푸시하세요. `gh` 가 PATH 에 없으면 `C:\Program Files\GitHub CLI\gh.exe` 를 씁니다.
WSL 에서는 `scripts/publish_release.sh` (새 판만).

## 소스

소스 코드는 비공개 저장소 [coredot-printer-src-v2](https://github.com/CoreDotToday/coredot-printer-src-v2)에서 관리합니다 (이 저장소의 `src/`에 체크아웃).

---

**CoreDotToday**
