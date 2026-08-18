# MaClean

macOS 기본 기술만 사용하는 안전 우선 정리 앱입니다. macOS 14 이상이 필요합니다.

```bash
make app
open dist/MaClean.app
```

앱에서 사용자 캐시·로그·휴지통, 실행 중인 일반 앱, `/Applications`와 `~/Applications`의 앱을 스캔합니다. 선택한 캐시와 로그는 삭제하고, 실행 중인 앱에는 정상 종료를 요청합니다. 설치 앱을 정리하면 `.app` 번들만 휴지통으로 이동하며 설정과 사용자 데이터는 유지합니다. 공유 폴더와 시스템 경로는 건드리지 않습니다.

검증:

```bash
make check
```

Developer ID 인증서와 `notarytool` 키체인 프로필을 준비한 뒤, 서명·공증·스테이플된 DMG를 만듭니다.

```bash
make release \
  BUNDLE_ID="com.example.maclean" \
  SIGN_IDENTITY="Developer ID Application: 이름 (TEAMID)" \
  NOTARY_PROFILE="maclean-notary"
```

결과물은 `dist/MaClean-0.1.0.dmg`이며 Gatekeeper 검사와 SHA-256 출력까지 자동으로 실행합니다.
