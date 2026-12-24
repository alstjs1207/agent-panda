<div align="center">

<img src="assets/AppIcon.png" alt="agent-panda 앱 아이콘" width="104">

# agent-panda

### 여러 AI의 작업을 한눈에. 끝나면 판다가 알려줘요.

Codex · Claude · Orca · Gemini와 함께 일하는 Mac을 위한 작업 모니터.

**[macOS용 다운로드](https://github.com/alstjs1207/agent-panda/releases/download/v2.6.0/agent-panda-2.6.0.dmg)** &nbsp; · &nbsp; [릴리스 노트](https://github.com/alstjs1207/agent-panda/releases/latest) &nbsp; · &nbsp; [사용 가이드](docs/guide.md)

<sub>v2.6.0 · macOS 14+ · Apple Silicon & Intel · SwiftUI 네이티브 앱</sub>

</div>

<br>

<img src="docs/images/hud-overview.png" alt="Codex, Claude, Orca의 진행 중인 작업과 입력 대기를 한 화면에서 보여주는 agent-panda HUD" width="100%">

<p align="center"><sub>제품 이미지는 실제 앱 UI에 데모 데이터를 넣어 렌더링한 화면입니다.</sub></p>

## 창을 오가며 확인하던 일을, 한곳에서

한쪽에서는 코드를 작성하고, 다른 쪽에서는 자료를 정리하고, 또 다른 작업은 승인을 기다립니다. agent-panda는 흩어진 AI 작업의 상태와 대화를 모아 보여주고, 내 확인이 필요한 순간에는 판다가 알려줍니다.

| 작업 상태 확인 | 필요한 순간에 알림 | 해당 작업으로 이동 |
| --- | --- | --- |
| 진행 중인 대화와 입력 대기를 HUD에서 함께 확인합니다. | 완료·입력 대기·오류·중단을 감지하면 판다가 등장합니다. | 앱 창, 브라우저 대화 탭, 연결된 CLI 세션으로 이어갑니다. |

## 작게 열어두고, 흐름은 놓치지 않게

HUD는 최근 활동 중인 작업을 최대 세 행으로 보여줍니다. 작업 제목, 상태, 확인 가능한 사용 한도를 함께 볼 수 있고, **상태 · 사용량 · 포커스** 모드로 전환할 수 있습니다.

일반 창으로 열어두거나 3.5인치 보조 모니터에 배치하세요. 가로·세로 전환, 항상 위 고정, 야간 밝기 조절도 지원합니다.

## 완료와 입력 대기는 판다에게 맡기세요

작업이 끝나면 점프하는 판다가, 입력이 필요하면 노트북으로 일하는 판다가 찾아옵니다. **대화 열기**로 해당 작업을 확인하거나 **나중에**를 눌러 하던 일을 이어갈 수 있습니다.

| 작업이 끝났을 때 | 입력을 기다릴 때 |
| --- | --- |
| <img src="docs/images/panda-completed.png" alt="Claude 작업 완료를 알리는 테라코타 배경의 판다 화면" width="100%"> | <img src="docs/images/panda-waiting.png" alt="Codex 입력 대기를 알리는 인디고 배경의 노트북 판다 화면" width="100%"> |

배경색으로 어느 에이전트의 알림인지 구분할 수 있습니다. **Codex 인디고 · Claude 테라코타 · Orca 청록 · Gemini 파랑 · 기타 보라.**

## 자주 쓰는 앱과 대화도 가까이에

홈에서는 실행 중인 에이전트와 사용 한도를 살펴보고, 앱 덱에서는 Mac 앱·웹 링크·CLI를 등록해 실행하세요. 작은 데스크톱 위젯으로 대화와 앱 바로가기를 곁에 둘 수도 있습니다.

<table>
  <tr>
    <td width="64%" valign="middle">
      <p><strong>내가 쓰는 앱을, 내가 정한 키로.</strong></p>
      <p>홈에서 작업과 사용 한도를 살펴보고, 위젯으로 앱 바로가기를 곁에 두세요. 앱 덱에는 Mac 앱·웹 링크·CLI를 함께 등록할 수 있습니다.</p>
      <ul>
        <li><strong>홈 실행 단축키</strong> — 기본 <code>⌥Space</code>. 설정에서 원하는 키로 바꾸고 저장합니다.</li>
        <li><strong>앱 덱</strong> — <code>⌘1</code>부터 <code>⌘9</code>까지 앱을 배치하고, 드래그해 순서를 바꿉니다.</li>
        <li><strong>새 AI 세션</strong> — 폴더와 CLI를 골라 Terminal에서 시작합니다. Git Worktree도 선택할 수 있습니다.</li>
        <li><strong>메뉴바와 위젯</strong> — 홈 창을 닫아도 앱을 전환하고, 남아 있는 판다 질문을 다시 열 수 있습니다.</li>
      </ul>
    </td>
    <td width="36%" valign="middle"><img src="docs/images/widget.png" alt="대화와 앱 바로가기를 제공하는 agent-panda 데스크톱 위젯" width="100%"></td>
  </tr>
</table>

## 함께 사용할 수 있는 에이전트

연결 방식에 따라 확인할 수 있는 정보가 다릅니다. agent-panda는 로컬 세션 기록과 앱 화면, 브라우저 탭에서 확인한 신호를 사용합니다.

| 에이전트 | 주요 연결 |
| --- | --- |
| **Codex** | 데스크톱 앱·CLI의 세션 기록과 작업 상태, 앱 화면의 승인 대기 |
| **Claude** | 데스크톱 앱·Claude Code의 대화와 작업·권한 요청 상태 |
| **Orca** | 로컬 Codex 세션 상태와 Orca 앱 이동 |
| **Gemini** | 데스크톱 대화의 생성·완료 상태, 사용 한도, Chrome 대화 탭 전환 |

다른 Mac 앱과 웹 링크, CLI 명령도 앱 덱에 추가할 수 있습니다. 상태 신호를 읽을 수 없는 항목은 **상태 확인 불가**로 표시합니다.

## 시작하기

1. **[최신 DMG를 다운로드하세요.](https://github.com/alstjs1207/agent-panda/releases/latest)** macOS 14 이상의 Apple Silicon·Intel Mac을 지원합니다.
2. **응용 프로그램 폴더로 옮기세요.** DMG를 열고 `agent-panda.app`을 `Applications` 폴더로 드래그한 뒤 실행합니다.
3. **필요한 연결을 허용하세요.** 대화·생성 상태를 읽으려면 **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 agent-panda를 허용합니다. 브라우저 탭 전환과 Terminal 실행에는 해당 앱의 자동화 권한도 필요합니다.

> **현재 버전은 테스트 배포본입니다.** Developer ID 서명·Apple 공증을 하지 않았습니다. 개발자 확인·공증 관련 경고가 뜨면 배포 출처를 확인한 뒤 [Apple의 앱 실행 안내](https://support.apple.com/ko-kr/102445)에 따라 해당 앱의 실행을 허용하세요.

Orca 세션 감지에는 Orca 앱과 로컬 `orca` CLI 설치가 필요합니다. 모든 기능은 macOS용이며 Windows는 지원하지 않습니다.

## 자주 묻는 질문

<details>
<summary><strong>판다는 언제 등장하나요?</strong></summary>

HUD가 열려 있고 **래서판다 질문**이 켜져 있을 때, 같은 대화의 작업 중 상태가 입력 대기·완료·오류·중단으로 바뀌면 등장합니다. 앱을 켜기 전에 이미 끝난 작업에는 자동으로 등장하지 않습니다.

한 번에 하나씩 표시하고 자동 알림 사이에는 30초 간격을 둡니다. 20초 후에는 HUD로 돌아가며, 남아 있는 질문은 위젯이나 메뉴바에서 다시 열 수 있습니다.

</details>

<details>
<summary><strong>출력이 잠시 멈추면 입력 대기로 판단하나요?</strong></summary>

입력 대기는 승인 버튼, 권한 요청 이벤트, Orca의 `waiting` 상태처럼 명시적인 신호로 판단합니다. CPU 사용량이나 출력이 없는 시간만으로 상태를 바꾸지 않습니다. 연결이나 권한 문제로 신호를 확인할 수 없으면 상태 확인 불가로 표시합니다.

</details>

<details>
<summary><strong>실제 작업 없이 판다 화면을 볼 수 있나요?</strong></summary>

**래서판다 → 래서판다 질문 화면 테스트**에서 에이전트별 배경이나 **입력 대기 화면 (Codex)**을 선택하세요. 테스트 화면의 버튼은 HUD로 돌아가며 실제 대화나 승인 요청을 실행하지 않습니다.

</details>

## 더 알아보기

- **[사용 가이드](docs/guide.md)** — 상태 감지 방식, 판다 알림, 단축키와 세션 관리
- **[개발 및 빌드](docs/guide.md#빌드-및-실행)** — 로컬 실행, Universal 앱·DMG 생성, 회귀 테스트
- **[릴리스 노트](https://github.com/alstjs1207/agent-panda/releases)** — 버전별 변경 사항과 다운로드
- **[이슈 등록](https://github.com/alstjs1207/agent-panda/issues)** — 버그 제보와 기능 제안
