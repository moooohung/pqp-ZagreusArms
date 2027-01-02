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
- **플레이:** 기존 기본 양상은 그대로 유지되며 자그레우스를 캐릭터로 추가하지 않습니다. 타격 타이밍, 사거리, 콤보 길이는 1편 무기의 정의를 바탕으로 옮겼고, 오메가 공격과 기술은 새로 추가했습니다.
- **호환성:** `MelinoeCallsForAid`(훈련장 소환 후 선택한 양상 복구) 및 `NikkelM-Zagreus_Journey`와 함께 사용할 수 있습니다.

## 오메가 공격과 기술

모든 지옥 무기에 오메가 공격과 오메가 기술이 있습니다. 원래 무기의 차지 동작은 마력을 쓰지 않고, 더 길게 누르면 마력을 소모해 오메가를 발동합니다. 돌진하면 충전이 취소되며 마력을 쓰지 않습니다.

| 무기 | 오메가 공격 (마력) | 오메가 기술 (마력) |
| --- | --- | --- |
| **스티기우스** | **10** — 찌르기가 관통 검기를 날림 | **15** — 내려친 자리에 5초 동안 적을 느리게 하고 피해를 주는 지대가 남음 |
| **바라타** | **20** — 회전 공격의 칼날이 앞으로 나아감 | **15** — 처음 맞힌 적 자리에 창이 꽂혀 6초 동안 주위를 계속 벰 |
| **아이기스** | **20** — 방패 돌진 끝에 충격파 발생 | **20** — 환영 방패 둘이 함께 날아감 |
| **코로나흐트** | **10** — 화살이 관통한 뒤 되돌아옴 | **25** — 화살 9발이 공격에 마지막으로 맞은 표식 대상에게 유도됨 |
| **말폰** | **15** — 5타 뒤에 강타 추가 | **12** — 적을 끌어당긴 뒤 올려침 |
| **엑사그리프** | **20** — 마지막 탄환 뒤에 관통탄 발사 | **20** — 유탄이 공중에 떠서 5초 동안 주위를 태운 뒤 폭발 |

## 다이달로스 망치

1편에서 가져온 무기별 다이달로스 망치 강화 61종이 기반 무기의 망치 대신 등장합니다.

| 무기 | 개수 | 강화 목록 |
| --- | :---: | --- |
| **스티기우스** | 10 | 쌍연 베기, 초신성, 세계 가르기, 이중 초신성, 방벽 가르기, 양날 베기, 잔혹한 찌르기, 그림자 베기, 저주받은 베기, 축재의 베기 |
| **바라타** | 11 | 내뻗는 찌르기, 연타 찌르기, 폭발 투창, 연쇄 꿰기, 방벽 꿰기, 흉포한 꿰기, 거대한 회전, 신속한 회전, 톱니 창끝, 충전 꿰기, 삼중 찌르기 |
| **아이기스** | 9 | 돌진 강타, 충전 사격, 공포의 투척, 폭발 귀환, 방벽 돌진, 급습 돌진, 분쇄 강타, 미노타우로스 돌진, 충전 투척 |
| **코로나흐트** | 11 | 쌍발 사격, 저격 사격, 폭발 사격, 연속 사격, 관통 일제 사격, 완벽한 사격, 끈질긴 일제 사격, 삼발 사격, 충전 일제 사격, 연쇄 사격, 근접 사격 |
| **말폰** | 9 | 긴 주먹, 방벽 강타, 폭발 어퍼컷, 비상 어퍼컷, 집중 주먹, 충격파 발사, 묵직한 주먹, 거신의 주먹, 흡혈 어퍼컷 |
| **엑사그리프** | 11 | 난사, 확산 사격, 로켓 폭탄, 삼연속 폭탄, 관통 사격, 델타 탄창, 집속 폭탄, 위험 폭탄, 폭발 탄환, 도탄 사격, 추적 탄환 |

## 은혜

제우스, 포세이돈, 데메테르, 아폴론, 아프로디테, 헤파이스토스, 헤스티아, 아레스, 헤라의 공격·기술 은혜를 받으면 무기 이펙트가 각 신의 색으로 바뀝니다.

## 알려진 제한 사항

- 코로나흐트의 활시위는 휘어지지 않습니다.
- 음성은 하데스 II의 기본 음성을 사용합니다 (멜리노에의 기존 대사 유지).
- 지원 언어는 영어와 한국어입니다.
- 은혜를 받아도 일반·차지 동작의 이펙트만 색이 바뀌며, 오메가 동작 고유의 이펙트는 무기의 기본 색을 유지합니다.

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
