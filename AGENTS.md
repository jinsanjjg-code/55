# 필수 AI 작업 지침

**모든 개발은 [jinsanjjg-code/55](https://github.com/jinsanjjg-code/55) 저장소에서만 수행한다.** 다른 저장소에는 프로젝트 변경사항을 적용하거나 커밋·푸시하지 않는다.

작업을 시작하기 전에 [DEVELOPMENT_RULES.md](DEVELOPMENT_RULES.md)와 [CLAUDE.md](CLAUDE.md)를 반드시 읽고 따른다.

**문서만 변경했을 때 프로젝트 전체 빌드·컴파일·패키징을 절대 실행하지 않는다.** 먼저 변경 파일과 diff를 확인하고 영향받는 범위만 검증한다. 문서 전용 변경은 문서 자체 검사만 필요할 때 수행하고 프로젝트 빌드는 생략한다. 코드가 변경된 경우에도 영향받는 최소 타깃과 테스트만 실행하며, 캐시와 증분 빌드를 적극 재사용한다. 문서 전용 커밋이 전체 빌드를 유발하지 않도록 CI 경로 필터 또는 job 조건도 유지한다.

저장소 범위와 최소 빌드 원칙의 자세한 규칙은 [DEVELOPMENT_RULES.md](DEVELOPMENT_RULES.md)를 따른다.
