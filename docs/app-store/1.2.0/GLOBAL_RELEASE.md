# Window Weather 1.2.0 글로벌 배포 준비

기존 Mac 앱 쌓임쌓임의 영어 현지화입니다. App Store 앱 ID는 `6833310691`, 번들 ID는 `org.windowweather.app`입니다. 영어와 한국어가 하나의 앱에 포함되어 있으며 기존 사용자의 설정과 업데이트 경로를 유지합니다.

2026년 12월 16일 App Store Connect에서 확인한 기존 앱의 기본 언어는 한국어이고, 앱 사용 가능 여부에는 175개 국가 또는 지역이 표시됐습니다. 1.1.0 빌드 19는 심사 대기 중이었습니다. 이 기록은 조회 시점 기준입니다. 2026년 12월 25일에는 1.1.0의 배포 준비 완료 상태를 확인하고, 1.2.0 빌드 24를 업로드해 새 버전에 연결했습니다. 한국어 기본 언어와 수동 출시 설정을 유지합니다.

## 제출 전 확인

1. GitHub의 `main`에 [영문 README](../../../README.en.md), [영문 지원 페이지](../../SUPPORT.en.md), [영문 개인정보 처리방침](../../PRIVACY.en.md)과 연결된 문서를 게시합니다. 2026년 12월 25일 커밋 `f7744b4` 반영 후 한영 URL 여섯 개가 로그인 없이 HTTP 200을 반환했습니다. 공개 후 로그인하지 않은 브라우저로 [영문 메타데이터](metadata.en-US.json)의 URL 세 개와 앱의 Help & Support, Privacy Policy를 확인합니다.
2. [검증 기록](../../releases/1.2.0/VALIDATION.md)에서 제품 소스와 서명 정보를 확인합니다. 각 배포 경로의 결과 폴더에서 `shasum -a 256 -c SHA256SUMS.txt`로 최종 파일을 대조합니다.
3. 1.1.0의 심사와 출시 상태를 다시 확인합니다. 기존 심사를 유지하고 새 버전 생성이 가능해지면 같은 macOS 앱에 1.2.0을 추가합니다.

## Mac App Store

- `dist/app-store/1.2.0-build24/`에 보관한 서명된 1.2.0 (24) 아카이브 또는 PKG를 사용합니다. 업로드 후 처리 상태와 버전·빌드 번호를 확인하고 빌드 24를 선택합니다.
- 앱 정보와 Mac 버전 정보에 영어(미국)를 추가합니다. [영어 원고](metadata.en-US.json)의 스토어 이름은 **Window Weather – Seasons**입니다. 기존 **Window Weather**는 다른 앱이 사용 중이어서 스토어 이름에만 Seasons를 덧붙였습니다. 설치된 앱의 영문 이름은 **Window Weather**입니다. 다른 입력 항목은 부제, 설명, 프로모션 문구, 키워드, 업데이트 내용 및 URL입니다. [한국어 원고](metadata.ko.json)는 기존 한국어 정보와 대조합니다. [영문 심사 메모](review-notes.en.txt)는 심사 정보에 사용합니다. JSON은 각 필드를 정리한 원고입니다.
- 두 언어에 각각 해당하는 `screenshots/en-US/`와 `screenshots/ko/`의 2560 × 1600 PNG를 **눈 → 비 → 낙엽 → 반딧불 → 별가루** 순으로 직접 등록합니다. 자동으로 복사된 한국어 이미지가 영어 항목에 남아 있지 않은지 확인합니다.
- 첫 영어판은 한국어를 기본 언어로 유지합니다. 지원하지 않는 스토어 언어에 영어를 표시하려면 영문 정보와 같은 규격의 영문 스크린샷을 승인받은 다음 후속 버전에서 기본 언어 전환을 검토합니다. 앱 자체의 기본 표시 언어는 영어입니다. [Apple 현지화 안내](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information/) · [스크린샷 규격](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- 기존 무료 가격, [국가별 사용 가능 여부](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store/), 개인정보 답변 및 계정에 표시된 지역별 요구 사항을 재확인합니다. 수동 출시를 전제로 한 원고이므로 실제 설정을 확인한 뒤 심사를 요청합니다. 승인·출시 후 한국과 미국 스토어에서 언어별 이름, 설명, 이미지, 버전 및 다운로드를 확인합니다.

## GitHub Releases와 Sparkle

- 공개 시 `v1.2.0`을 검증한 코드에 연결합니다. [영어 안내](../../releases/1.2.0/RELEASE_NOTES.en.md)와 [한국어 안내](../../releases/1.2.0/RELEASE_NOTES.ko.md)를 함께 제공합니다.
- `dist/releases/1.2.0-build23/`의 `WindowWeather-1.2.0-macOS-universal.dmg`, `WindowWeather-1.2.0-macOS-universal.zip`, `WindowWeather-1.2.0-update.zip`, `appcast.xml`, `SHA256SUMS.txt`만 첨부합니다. 파일 이름을 유지하고 다섯 파일이 완비된 다음 최신 정식 릴리스로 공개합니다. 스토어용 설치 패키지, 검증 자료와 공증 상태 파일은 포함하지 않습니다.
- 공개 후 GitHub에서 다시 내려받아 체크섬을 확인합니다. `releases/latest/download/appcast.xml`이 1.2.0 빌드 23을 가리키는지, 서명된 업데이트 ZIP이 열리는지, 기존 버전과 현재 버전에서 업데이트 판단이 맞는지 확인합니다. 한국어 README의 최신 버전과 다운로드 링크도 함께 갱신합니다.
