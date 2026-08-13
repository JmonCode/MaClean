# MaClean

macOS 기본 기술만 사용하는 안전 우선 정리 앱입니다. macOS 14 이상이 필요합니다.

```bash
make app
open dist/MaClean.app
```

앱에서 사용자 캐시·로그·휴지통, 실행 중인 일반 앱, `/Applications`와 `~/Applications`의 앱을 스캔합니다. 선택한 캐시와 로그는 삭제하고, 실행 중인 앱에는 정상 종료를 요청합니다. 설치 앱을 정리하면 번들 ID나 앱 이름으로 정확히 식별되는 사용자 설정·캐시·컨테이너도 앱과 함께 휴지통으로 이동합니다. 공유 폴더와 시스템 경로는 건드리지 않습니다.

검증:

```bash
make check
```
