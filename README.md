# enssa (엔싸)

주행 속도에 맞춰 엔진 소리를 차량 스피커로 재생하는 iOS 네이티브 앱입니다. 현재 1단계(사운드 엔진)까지 구현되어 있습니다.

![앱 화면](design/screenshots/overview.jpg)

## 현재 범위 (1단계)

- 대시보드: 현재 엔진, RPM 게이지, 기어, 속도, 재생/정지
- 스로틀 슬라이더로 정차 중 공회전~최고 RPM 테스트 (REV 모드)
- 스로틀로 가상 주행을 돌려 변속과 속도 변화를 책상에서 확인 (DRIVE 모드)
- 내장 엔진 1종(V8), RPM 구간별 루프의 피치 변조와 교차 페이드

GPS 속도 연동, 백그라운드 재생, 엔진 라이브러리, 커스텀 엔진 녹음은 다음 단계입니다.

## 빌드와 실행

요구 사항: Xcode(iOS 17 이상 SDK), [XcodeGen](https://github.com/yonaskolb/XcodeGen). 외부 라이브러리는 쓰지 않습니다.

```sh
xcodegen generate          # project.yml -> EngineSound.xcodeproj
open EngineSound.xcodeproj # EngineSound 스킴을 시뮬레이터나 기기에서 실행
```

빌드와 단위 테스트를 한 번에 돌리려면:

```sh
bash scripts/verify.sh     # 기본 대상: iPhone 18 Pro 시뮬레이터 (VERIFY_DESTINATION 으로 변경)
```

빌드 산출물은 프로젝트 폴더 밖(`~/Library/Developer/Xcode/DerivedData/EngineSound-verify`)에 둡니다. Dropbox나 iCloud처럼 동기화되는 폴더 안에서 빌드하면 코드 서명이 실패하기 때문입니다.

## 구조

| 경로 | 내용 |
|---|---|
| `EngineSound/Core/` | `SpeedProvider`(속도 입력) → `Drivetrain`(RPM·기어·부하) → `EngineSynth`(재생), 이를 묶는 `EngineController` |
| `EngineSound/DesignSystem/` | 색·타이포·간격·모션 토큰과 공용 도형 |
| `EngineSound/UI/` | 스플래시, 대시보드, 안전 안내와 그 구성 요소 (값만 받아 그리는 뷰) |
| `EngineSound/App/` | 앱 진입점과 코어 ↔ 화면 연결 |
| `EngineSound/Resources/Engines/` | 엔진 프로필(JSON)과 음원 |
| `EngineSoundTests/` | 구동계 계산, 교차 페이드, 오프라인 렌더 검사 |

## 엔진 음원

엔진 하나는 `Resources/Engines/{engineId}/` 폴더의 JSON 한 개와 음원 묶음입니다.

- 루프 파일명: `{engineId}_{rpm}_{on|off}.caf` — `on`은 가속(부하), `off`는 감속(무부하). 예: `v8_3050_on.caf`
- 후연소음: `pop1.caf`, `pop2.caf`
- 형식: 모노, 44.1kHz, 이음매 없이 반복되는 루프
- 인접 루프의 RPM 간격은 재생 속도가 대략 0.8~1.25배 안에 들도록 잡습니다.

지금 들어 있는 V8 음원은 `scripts/generate_placeholder_audio.py`가 합성한 자리표시자입니다. 실제 녹음으로 바꿀 때는 같은 파일명으로 교체하고 `v8.json`의 `loops` 목록을 맞추면 됩니다. 음원은 직접 녹음했거나 상업적 이용이 허락된 것만 사용하세요.

```sh
python3 scripts/generate_placeholder_audio.py   # 자리표시자 음원과 v8.json 재생성 (numpy, afconvert 필요)
python3 scripts/make_app_icon.py                # 앱 아이콘과 런치 로고 재생성 (Pillow, numpy 필요)
```

## 디버그 실행 인자

디버그 빌드는 화면 확인용 실행 인자를 받습니다.

```sh
xcrun simctl launch booted app.enssa.enginesound \
  -hasSeenSafetyNotice YES -demoAutoplay YES -demoThrottle 0.7 -demoMode drive -demoMuted YES
```

## 주의

엔진 소리는 경적이나 긴급차량 사이렌 같은 바깥 소리를 가릴 수 있습니다. 차량 실내 스피커로만 사용하고, 조작은 정차 중에만 하세요.
