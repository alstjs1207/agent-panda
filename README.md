# AgentDock

Gemini, Codex, Claude 등 실행 중인 AI 에이전트 프로세스와 Aside, Ego Lite 같은 자주 사용하는 Mac 앱을 한곳에서 관리하는 네이티브 macOS 데스크탑 앱입니다.

## 주요 기능

- **대시보드**: 감지된 AI 에이전트 프로세스 수, 진행 중인 채팅 세션, 고정된 자주 쓰는 앱 빠른 실행, 워크스페이스 현황을 한눈에 확인
- **AI 에이전트 프로세스 모니터링**: 기본 5초마다 `ps` 및 `NSWorkspace`를 스캔해 실행 중인 CLI(`gemini`, `codex`, `claude`, `aider`, `ollama`) 및 데스크탑 AI 앱(Claude, ChatGPT, Cursor, Windsurf 등)의 PID, CPU, 메모리, 실행 시간을 표시하고 창/터미널 전환, 세션 등록, 종료 지원
- **진행 중인 AI 채팅 세션 트래커**: Gemini / Codex / Claude 등에서 진행 중인 대화와 작업 경로, URL, 메모를 `진행 중 / 응답 대기 / 일시정지 / 완료` 상태로 관리 (`~/Library/Application Support/AgentDock/store_v3.json`에 자동 저장)
- **자주 사용하는 앱 관리**: Gemini, Gemini CLI, Claude, Claude Code, Codex, Aside, Ego Lite 기본 등록. Mac 앱(`.app` 파일 선택기), 웹 앱(URL), CLI 명령어를 자유롭게 추가/고정/실행/종료 가능
- **워크스페이스 루틴**: 여러 앱을 묶어 원클릭으로 일괄 실행 (예: `AI 개발 모드`, `리서치 & 데일리`)
- **메뉴바 상주(MenuBarExtra)**: 메인 창을 닫아도 상단 메뉴바에서 실행 중인 AI 프로세스 수 확인 및 자주 쓰는 앱 즉시 전환

- **실행 중인 대화**: 채팅 목록과 3.5인치 HUD에서 제목과 최근 질문·답변을 표시합니다. 실행 행에 표시하는 기록은 목록에서 중복 표시하지 않습니다. Gemini 데스크톱 본문을 읽으려면 손쉬운 사용 권한이 필요합니다. Chrome 탭 감지와 전환에는 Chrome 자동화 권한이 필요합니다.
- **새 AI 세션**: 작업 폴더와 CLI를 선택한 뒤 Terminal에서 실행합니다. Worktree를 켜면 Git 저장소와 브랜치 이름을 확인하고, 실행을 시작하지 못하면 입력 화면에 이유를 표시합니다.

저장 파일을 읽을 수 없거나 실행 도중 파일이 교체되면 AgentDock은 원본을 보존하고 메인 창에 저장 상태를 표시합니다.

## 빌드 및 실행

```bash
chmod +x build_app.sh
./build_app.sh
open AgentDock.app
```

원하면 `AgentDock.app`을 `/Applications` 폴더로 복사해서 Spotlight나 Dock에서 바로 실행할 수 있습니다.

## 회귀 테스트

Swift 6 도구 체인에서 프로젝트 폴더의 `./test_app.sh`를 실행합니다. 테스트는 임시 파일과 가짜 CLI를 사용해 저장 파일 보존, Git Worktree 실행 실패, Gemini 대화 읽기와 사용 한도 표시를 검증합니다.
