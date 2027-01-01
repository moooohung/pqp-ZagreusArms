# pqp-ZagreusArms

[English](https://github.com/moooohung/pqp-ZagreusArms/blob/main/README.md)

멜리노에가 1편 《하데스》의 지옥 무기 6종을 하데스 II의 무기 양상으로 다루는 모드입니다. 3D 모델, 모션, 이펙트, 제단 아이콘을 멜리노에 스타일에 맞춰 새로 제작했습니다.

![The six arms, Hades and Melinoë](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/arms.webp)

## 지옥 무기 6종

| 무기 | 무기 슬롯 | 공격 | 기술 | 차지 / 재장전 |
| --- | --- | --- | --- | --- |
| **스티기우스** (저승의 검) | 자매 쌍검 | 3연속 베기 | 주위 지면 내려치기 | — |
| **바라타** (영원의 창) | 마녀의 지팡이 | 3연속 찌르기 | 투척 후 회수(공격) 또는 돌진(기술) | 공격 길게 눌러 2단계 회전 공격 |
| **아이기스** (혼돈의 방패) | 월장석 도끼 | 방패 타격 | 튕기는 방패 투척 | 공격 길게 눌러 방어 및 돌진 |
| **코로나흐트** (심장을 노리는 활) | 그늘진 횃불 | 시위 당겨 사격 | 부채꼴 화살 발사 | 공격 길게 눌러 조준·차지 |
| **말폰** (쌍둥이 주먹) | 검은빛 외투 | 빠른 5연타 | 치솟는 어퍼컷 | — |
| **엑사그리프** (강철의 포) | 은백색 해골 | 탄환 연사 (12발 탄창) | 포물선 유탄 발사 | 탄약 소진 시 자동 재장전 |

## 모션

| 스티기우스 | 바라타 | 아이기스 |
| :---: | :---: | :---: |
| ![Stygius](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_sword.webp) | ![Varatha](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_spear.webp) | ![Aegis](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_shield.webp) |

| 코로나흐트 | 말폰 | 엑사그리프 |
| :---: | :---: | :---: |
| ![Coronacht](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_bow.webp) | ![Malphon](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_fist.webp) | ![Exagryph](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_gun.webp) |

## 설치

Hades II 커뮤니티에서 **r2modman** 또는 **Thunderstore App**으로 설치합니다. `manifest.json`에 적힌 필수 의존성(`Hell2Modding`, `ENVY`, `Chalk`, `ModUtil`, `AspectExtender`)은 모드 매니저가 함께 설치합니다.

1편 《하데스》 설치나 별도 변환 과정은 필요하지 않습니다.

## 해금 및 사용

- **해금:** 은빛 샘에서 무기 양상 시스템을 해금한 뒤 각 양상을 **은 1개**로 해금할 수 있습니다.
- **강화:** 2~4등급은 각각 **악몽 1개**, 5등급은 **악몽 2개**가 필요합니다. 등급마다 일반 공격·기술 피해량이 **+5%**씩 증가합니다 (1~5등급 기준 +5% / +10% / +15% / +20% / +25%).
- **플레이:** 기존 기본 양상은 그대로 유지되며 자그레우스를 캐릭터로 추가하지 않습니다. 타격 타이밍, 사거리, 콤보 길이는 1편 무기의 정의를 바탕으로 옮겼습니다.
- **호환성:** `MelinoeCallsForAid`(훈련장 소환 후 선택한 양상 복구) 및 `NikkelM-Zagreus_Journey`와 함께 사용할 수 있습니다.

## 알려진 제한 사항

- 코로나흐트의 활시위는 휘어지지 않습니다.
- 음성은 하데스 II의 기본 음성을 사용합니다 (멜리노에의 기존 대사 유지).
- 지원 언어는 영어와 한국어입니다.
- 1편 무기를 따르므로 오메가(마력 소모) 기술은 없습니다.

## 크레딧

- `tools/gr2forge`는 [deppth2](https://github.com/SGG-Modding/deppth)의 `.pkg` 및 `.pkg_manifest` 바이너리 포맷을 이식해 사용합니다 (MIT License, Copyright (c) 2020 quaerus, 전문은 `tools/gr2forge/src/pkg.rs` 참고).
- 《하데스》와 《하데스 II》의 권리는 Supergiant Games에 있습니다. 이 모드는 비공식 팬 모드입니다.

## 라이선스

**GPL-3.0**을 따르며, 이 저장소의 이전 버전에도 동일하게 적용됩니다. Supergiant Games의 저작물에는 이 라이선스가 적용되지 않습니다.

## 소스에서 빌드하기

- **gr2forge:** `tools/gr2forge`에 있는 Rust(edition 2024) CLI 도구입니다. 해당 폴더에서 `cargo build --release`로 빌드합니다. Hades II `Ship` 폴더의 `granny2_x64.dll`(`--ship` 또는 `HADES2_SHIP`)을 불러와 `.gpk`/`.sdb` 컨테이너, `.pkg`/`.pkg_manifest` 텍스처 패키지, Lua/SJSON 정의를 생성합니다(`gr2forge --ship <Ship> all ...`).
- **패키징:** `tools/sync-arm.ps1`은 `gr2forge all`을 실행하고 `plugins/` 및 `plugins_data/` 패키지를 구성하며, `-Install` 스위치로 `ReturnOfModding`에 설치할 수 있습니다.
- **아트 원본:** 3D 모델(`.glb`), 모션 클립, 스프라이트, 이펙트 설정, 변환된 1편 정의 파일은 현재 이 저장소에 포함되어 있지 않습니다.
- **이전 실험:** 멜리노에를 자그레우스로 바꾸려던 이전 시도는 `zagreus-transform` 브랜치와 `zagreus-2d-puppet` 태그에 남아 있습니다.
